package RunCapture;
# ABSTRACT: run a command for a test and capture stdout and stderr without deadlock
our $VERSION = '0.001';
use strict;
use warnings;
use Exporter 'import';
use IPC::Open3 qw( open3 );
use Symbol qw( gensym );
use File::Temp ();

our @EXPORT_OK = qw( run_capture script_file posix_bash );

# run_capture(\@cmd, $stdin_data) returns ($stdout, $stderr, $exit_code).
#
# stdout and stderr are redirected to temp files, stdin comes from one. A
# reader that drains stdout to EOF before it looks at stderr deadlocks as soon
# as the child writes more to stderr than a pipe holds (a few KiB on Windows,
# 64 KiB on Linux), and a writer that feeds stdin while the child fills its
# stdout pipe does the same. Files have no such limit, and need neither select()
# nor a thread, so this works on MSWin32 as well.
sub run_capture {
  my ( $cmd, $stdin_data ) = @_;

  my $in  = File::Temp->new( TEMPLATE => 'rc-in-XXXXXX',  TMPDIR => 1 );
  my $out = File::Temp->new( TEMPLATE => 'rc-out-XXXXXX', TMPDIR => 1 );
  my $err = File::Temp->new( TEMPLATE => 'rc-err-XXXXXX', TMPDIR => 1 );
  binmode $_ for $in, $out, $err;
  print {$in} $stdin_data if defined $stdin_data;
  close $in;

  open my $stdin_fh, '<', $in->filename or die "open stdin file: $!";
  binmode $stdin_fh;
  my $pid = open3( '<&' . fileno($stdin_fh), '>&' . fileno($out), '>&' . fileno($err), @$cmd );
  waitpid $pid, 0;
  my $status = $?;
  close $stdin_fh;

  my $read = sub {
    my $f = shift;
    open my $fh, '<', $f->filename or die "open capture file: $!";
    binmode $fh;
    local $/;
    return scalar( <$fh> ) // '';
  };
  return ( $read->($out), $read->($err), $status >> 8 );
}

# script_file($text) writes $text to a temp file and returns the File::Temp
# object (its filename is the path; the file lives as long as the object).
# Program text never goes on a child's command line: on MSWin32 even system
# LIST and open3 join the arguments into one command line, and an argument
# with embedded double quotes or newlines is cut there. A script file is
# the same on every platform.
sub script_file {
  my ( $text, $suffix ) = @_;
  my $f = File::Temp->new( TEMPLATE => 'rc-script-XXXXXX', TMPDIR => 1, SUFFIX => $suffix // '' );
  binmode $f;
  print {$f} $text;
  close $f;
  return $f;
}

# posix_bash() is true when `bash` on PATH runs a script file and a #!/bin/sh
# stub found through PATH. It is false on MSWin32 (PATH separator, and
# whether bash there is Git Bash, WSL's launcher or missing is not known)
# and wherever bash is absent.
sub posix_bash {
  return 0 if $^O eq 'MSWin32';
  my $probe = script_file("echo ok\n");
  my ($out, undef, $rc) = run_capture( [ 'bash', $probe->filename ] );
  return ( $rc == 0 && $out =~ /\Aok\n\z/ ) ? 1 : 0;
}

1;

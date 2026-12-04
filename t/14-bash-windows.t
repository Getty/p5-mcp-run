#!/usr/bin/env perl
use strict;
use warnings;
use Test::More;
use IPC::Open3 qw( open3 );
use Symbol     qw( gensym );
use Path::Tiny qw( path tempfile );

use MCP::Run::Bash;

# Perl on MSWin32 has neither fork without exec (open3 with '-'), nor process
# groups, nor select() on pipes: every command ran into the timeout and came
# back as 124. MCP::Run::Bash refuses to start there, in one line that says
# why - and has to load there to say it.

subtest 'loads where POSIX has no SIGHUP' => sub {
  # Windows has no SIGHUP macro, and POSIX's SIGHUP dies there ("Your vendor
  # has not defined POSIX macro SIGHUP"). Loading the module must not call it.
  my $lib    = path($0)->parent->parent->child('lib')->realpath;
  my $script = tempfile( SUFFIX => '.pl' );
  $script->spew(<<'PERL');
require POSIX;
{ no warnings 'redefine';
  *POSIX::SIGHUP = sub { die "Your vendor has not defined POSIX macro SIGHUP, used\n" } }
require MCP::Run::Bash;
print "loaded\n";
PERL
  my $pid = open3( my $in, my $out, my $err = gensym, $^X, "-I$lib", "$script" );
  close $in;
  my $stdout = do { local $/; <$out> } // '';
  my $stderr = do { local $/; <$err> } // '';
  waitpid $pid, 0;
  # the child's STDOUT is text-mode: the line ends in CRLF on Windows
  $stdout =~ s/\r?\n\z//;
  is $stdout, 'loaded', 'MCP::Run::Bash loads' or diag $stderr;
};

subtest 'refuses to start on MSWin32' => sub {
  local $^O = 'MSWin32';
  my $server = eval { MCP::Run::Bash->new( name => 'TestServer' ) };
  my $error  = $@;
  ok !$server, 'no server';
  like $error, qr/\AMCP::Run::Bash does not run on Windows\b/, 'says so';
  like $error, qr/fork.*process groups.*select\(\) on pipes/, 'and why';
  like $error, qr/\A[^\n]+\n\z/, 'in one line';
};

subtest 'and nowhere else' => sub {
  # Pinned, so that "elsewhere" is elsewhere when the suite runs on MSWin32.
  for my $os (qw( linux darwin freebsd cygwin )) {
    local $^O = $os;
    my $server = eval { MCP::Run::Bash->new( name => 'TestServer' ) };
    isa_ok $server, 'MCP::Run::Bash', "server on $os" or diag $@;
  }
};

done_testing;

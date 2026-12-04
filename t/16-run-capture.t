#!/usr/bin/env perl
use strict;
use warnings;
use Test::More;
use lib 't/lib';
use RunCapture qw( run_capture script_file );

# The helper t/40 and t/50 run the bin scripts with. A capture that reads
# stdout to EOF before it looks at stderr hangs once the child writes more to
# stderr than a pipe holds - a few KiB on Windows, where it hung the smoke
# run for an hour.

# The child runs from a script file: program text with double quotes is cut on
# a Windows command line.
my $script = script_file( q{ print STDERR 'e' x 1048576; print STDOUT "out\n"; close STDOUT; exit 3 } );
my $child  = $script->filename;

# Control: the naive pipe reader really deadlocks on this child (where alarm
# exists to bound the demonstration), so the test below can fail.
SKIP: {
  skip 'no alarm on MSWin32', 1 if $^O eq 'MSWin32';
  require IPC::Open3;
  require Symbol;
  my $pid = IPC::Open3::open3( my $in, my $out, my $err = Symbol::gensym(), $^X, $child );
  close $in;
  my $hung = !eval {
    local $SIG{ALRM} = sub { die "alarm\n" };
    alarm 5;
    my $stdout = do { local $/; <$out> };
    alarm 0;
    1;
  };
  alarm 0;
  kill 'KILL', $pid;
  waitpid $pid, 0;
  ok $hung, 'control: reading stdout to EOF first blocks on a full stderr pipe';
}

my @result;
my $finished = eval {
  local $SIG{ALRM} = sub { die "alarm\n" } if $^O ne 'MSWin32';
  alarm 30 if $^O ne 'MSWin32';
  @result = run_capture( [ $^X, $child ] );
  alarm 0 if $^O ne 'MSWin32';
  1;
};
ok $finished, 'run_capture returns although the child fills the stderr pipe' or diag $@;
my ( $stdout, $stderr, $rc ) = @result;
like $stdout // '', qr/\Aout\r?\n\z/, 'stdout is complete';
is length( $stderr // '' ), 1048576, 'all of stderr is captured';
is $rc, 3, 'exit code is the child\'s';

my ($echo) = run_capture( [ $^X, '-e', 'local $/; print scalar <STDIN>' ], 'x' x 1048576 );
is length( $echo // '' ), 1048576, 'a stdin larger than a pipe is fed and echoed back';

done_testing;

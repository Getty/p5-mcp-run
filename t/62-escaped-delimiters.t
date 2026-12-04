#!/usr/bin/env perl
use strict;
use warnings;
use Test::More;
use Path::Tiny qw( path );

# Before 5.22 perl could not escape the delimiter of a bracketed pattern: in a
# qr with parens as delimiters it dropped the backslash in front of a paren,
# so a paren meant literally became a group - "Unmatched (" when the module
# compiles, or a pattern that quietly matches something else (perl5220delta).
# The distribution runs on 5.20, which no CI job covers, so this test keeps
# such a pattern out of the code: a literal paren goes into qr{}, a literal
# brace into qr(), a literal bracket into either.

my %close = ( '(' => ')', '[' => ']', '{' => '}' );

my @files;
for my $dir (qw( bin lib t )) {
  path($dir)->visit(
    sub { push @files, $_ if -f && ( $dir eq 'bin' || /\.(?:pm|t)\z/ ) },
    { recurse => 1 },
  );
}

for my $file ( sort @files ) {
  my $code = $file->slurp_utf8;
  my @escaped;
  while ( $code =~ /\b(?:qr|m)([(\[{])/g ) {
    my ( $open, $start ) = ( $1, pos($code) );
    my ( $at, $depth, $bad ) = ( $start, 1, 0 );
    while ( $depth && $at < length $code ) {
      my $c = substr $code, $at++, 1;
      if ( $c eq '\\' ) {
        my $next = substr $code, $at++, 1;
        $bad ||= $next eq $open || $next eq $close{$open};
      }
      elsif ( $c eq $open )         { $depth++ }
      elsif ( $c eq $close{$open} ) { $depth-- }
    }
    my $line = 1 + ( substr( $code, 0, $start ) =~ tr/\n// );
    push @escaped, "$file line $line" if $bad;
    pos($code) = $at;
  }
  ok !@escaped, "$file: no pattern escapes its own bracket delimiter"
    or diag join "\n", map {"escaped delimiter at $_ - use other brackets"} @escaped;
}

done_testing;

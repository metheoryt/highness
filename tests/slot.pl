#!/usr/bin/env perl
# slot.pl <run pid>[,<pid>] <pool dir> <slots> <command>...: run one test file in a slot of the machine's pool
# (highness#634). tests/run.sh starts every file through it, so all runs on a machine share the slots.
#
# A slot is a file in the pool dir, held by a kernel lock (flock): it comes back by itself when its
# holder dies, however it dies, so nothing is ever cleaned up and no run can take another's slot.
# The slot files stay; an unlocked one is free. perl, because macOS has no flock command.
#
# The command runs in a process group of its own, this process with it. When the run (either pid) is
# gone, that group and all it started are ended, by their ids, and then the slot is let go: xargs
# outlives a killed run and would go on through its list. Exit 255 then: it makes xargs stop.
# The command's own exit never reaches xargs: its result is in the file it writes.
use strict;
use warnings;
use Fcntl ':flock';

my ($run, $pool, $slots, @cmd) = @ARGV;
sub gone { scalar grep { !kill 0, $_ } split /,/, $run }
sub nap { select undef, undef, undef, $_[0] }
sub fail { print STDERR "tests/slot.pl: $_[0]\n"; exit 255 }

fail('usage: slot.pl <run pid>[,<pid>] <pool dir> <slots> <command>...') unless @cmd;
exit 255 if gone();
setpgrp(0, 0);

# perl closes these files in what it executes ($^F), so a process a test leaves behind holds no slot.
my @slot;
for my $n (1 .. $slots) {
  open my $f, '>>', "$pool/slot-$n" or fail("$pool/slot-$n: $!");
  push @slot, $f;
}
my $mine;
until ($mine) {
  exit 255 if gone();
  for my $f (@slot) { if (flock $f, LOCK_EX | LOCK_NB) { $mine = $f; last } }
  nap(0.1) unless $mine;
}

my $pid = fork;
fail("fork: $!") unless defined $pid;
if (!$pid) { exec { $cmd[0] } @cmd or do { print STDERR "tests/slot.pl: $cmd[0]: $!\n"; exit 127 } }
until (waitpid($pid, 1) == $pid) {   # 1: WNOHANG, on Linux and macOS
  if (gone()) { finish(); exit 255 }
  nap(0.1);
}
exit 0;

# finish: end the command and everything below it. Some of a test's children have a group of their own
# (lib/hi-lib.sh, timed), so the tree is read from ps, not only the group signalled.
sub finish {
  $SIG{TERM} = 'IGNORE';
  my @below = below();
  kill 'TERM', @below if @below;
  for (1 .. 20) { waitpid($pid, 1); last unless grep { kill 0, $_ } @below; nap(0.1) }
  my %seen; my @left = grep { !$seen{$_}++ } @below, below();
  kill 'KILL', @left if @left;
  waitpid($pid, 0);
}

# below: the command, all under it, and what was left behind in this process's group; never this one.
sub below {
  my (%kids, @next);
  for (`ps -A -o pid= -o ppid= -o pgid=`) {
    my ($p, $pp, $g) = split;
    push @{$kids{$pp}}, $p;
    push @next, $p if $g == $$ && $p != $$;
  }
  my (%seen, @all);
  unshift @next, $pid;
  while (@next) { my $p = shift @next; next if $seen{$p}++; push @all, $p; push @next, @{$kids{$p} || []} }
  return @all;
}

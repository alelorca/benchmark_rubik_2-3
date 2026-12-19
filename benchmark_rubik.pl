#!/usr/bin/env perl
########################################################################
#                                                                      #
#  Copyright 2011. Alejandro Lorca <alelorca@yahoo.es>                 #
#                                                                      #
#  Licensed under the Apache License, Version 2.0 (the "License");     #
#  you may not use this file except in compliance with the License.    #
#  You may obtain a copy of the License at                             #
#                                                                      #
#  http://www.apache.org/licenses/LICENSE-2.0                          #
#                                                                      #
#  Unless required by applicable law or agreed to in writing, software #
#  distributed under the License is distributed on an "AS IS" BASIS,   #
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or     #
#  implied. See the License for the specific language governing        #
#  permissions and limitations under the License.                      #
#                                                                      #
#  Project https://github.com/alelorca/benchmark_rubik_2-3             #
#  Based on an own project Rubik_2^3, 2009                             #
#  Lightweight and fast Benchmark offering an estimation of the        #
#  HEPSPEC2006/core Benchmark                                          #
#                                                                      #
########################################################################

use strict;
use warnings;
use Getopt::Long;
use threads;
use List::Util qw( min max );

# Show every result as soon as it is ready
$| = 1;

# Version
my $code_version = '1.4';
my ($help, $version, $license, $debug, $quiet, $single, $multi, $noheader, $output, $calibrate, $alternative, $max_instances);

# The getoptions parses the cli
GetOptions('help' => \$help, 'version' => \$version, 'license' => \$license, 'debug' => \$debug, 'quiet' => \$quiet, 'single' => \$single, 'multi' => \$multi, 'noheader' => \$noheader, 'output=s' => \$output, 'calibrate=s' => \$calibrate, 'alternative' => \$alternative, 'max-instances=i' => \$max_instances) or Print_usage(1);
Print_error("Unexpected argument '$ARGV[0]'") if @ARGV;

Print_usage(0) if $help;
Print_version() if $version;
Print_license() if $license;
Print_error('--output can not be used with --multi, all the instances would write to the same file') if defined $output and $multi;

if (defined $max_instances){
	Print_error('--max-instances can only be used with --multi') unless $multi;
	Print_error('--max-instances needs a number greater than 0') if $max_instances < 1;
}

# Alternative scales. In HS23 (HEPScore23) the score is the one of the complete
# machine with all its CPUs in use. In GB6 and GB7 (Geekbench 6 and 7) it is the
# single-core one, and in GB6M and GB7M the multi-core one. Their scores are not
# comparable, so they are different scales
my %scale_uses_all_cpus = (HS23 => 1, GB6 => 0, GB7 => 0, GB6M => 0, GB7M => 0);
my ($calibrate_scale, $calibrate_score);
if (defined $calibrate){
	($calibrate_scale, $calibrate_score) = $calibrate =~ /^(\w+):(\d+(?:\.\d+)?)$/;
	if (! $calibrate_score or ! exists $scale_uses_all_cpus{$calibrate_scale}){
		Print_error("--calibrate needs a scale and its score, like HS23:512.5, GB6:1300 or GB7:1100");
	}
	Print_error('--calibrate can not be used with --multi, --output or --alternative') if $multi or defined $output or $alternative;
}

# Preparing the execution
my $hostname = `uname -n`;
chomp($hostname);
Print_debug("Preparing the execution of the benchmark rubik in host $hostname, may take few minutes...");
# The engine is next to this script, wherever it is called from
my $directory = $0 =~ m{^(.*)/}s ? "$1/" : './';
my $executable = $directory . 'rubik_2^3/rubik_2^3';
if ( ! -e $executable and -e $directory . 'Makefile' ){
	Print_debug("The binary $executable does not exist yet, running make");
	# The messages are only shown if it fails, to keep them out of the log
	my $messages = `make -s -C @{[Quote($directory)]} 2>&1`;
	Print_error("The binary $executable could not be made:\n$messages") if $?;
}
Print_error("The binary $executable does not exist") if ! -e $executable;

my $calibration_file = $directory . 'calibration.csv';
my $calibration_header = 'Scale,Score,N_threads,Elapsed,Coefficient,CPU,Cores,Date';
# Elapsed time of the run with one instance, for the scales of Geekbench
my $elapsed_single;
my %alternative_coefficients = $alternative ? Get_alternative_coefficients() : ();
# The measurement of time is written to the descriptor 3, which is what we
# read. The output of the engine goes to stderr, or nowhere if quiet
my $redirection = defined $quiet ? '3>&1 1>/dev/null' : '3>&1 1>&2';


if (defined $calibrate){
	Calibrate();
}
else {
	Threaded_runs();
}

########################################################################
#                                                                      #
#   Sub Get_processors                                                 #
#                                                                      #
########################################################################
sub Get_processors {
	my $max_proc = `/bin/grep ^processor /proc/cpuinfo | wc -l`;
        chomp($max_proc);
	Print_debug("Found $max_proc processing units");
	return $max_proc;	
}
########################################################################
#                                                                      #
#   Sub Get_processor_runs                                             #
#                                                                      #
########################################################################
sub Get_processor_runs {
# This subroutine returns an array of integers which make sense in order
# to run several times a benchmarking with different simultaneous threads
	my $max_proc = Get_processors();
	my @proc_array;
	for (my $proc = 4*$max_proc; $proc != 0; $proc = int($proc/2)){
		push(@proc_array, $proc);
	}
	return reverse @proc_array;
}
########################################################################
#                                                                      #
#   average                                                            #
#                                                                      #
########################################################################
#http://andrewstechhints.blogspot.com.es/2010/02/standard-deviation-in-perl.html
sub average {
        my (@values) = @_;

        my $count = scalar @values;
        my $total = 0; 
        $total += $_ for @values; 

        return $count ? $total / $count : 0;
}
########################################################################
#                                                                      #
#   stddev                                                             #
#                                                                      #
########################################################################
#http://andrewstechhints.blogspot.com.es/2010/02/standard-deviation-in-perl.html
sub std_dev {
        my ($average, @values) = @_;

        my $count = scalar @values;
        my $std_dev_sum = 0;
        $std_dev_sum += ($_ - $average) ** 2 for @values;

        return $count ? sqrt($std_dev_sum / $count) : 0;
}
########################################################################
#                                                                      #
#   Print threaded result header                                       #
#                                                                      #
########################################################################
sub  Print_threaded_result_header{
	my $header = 'Hostname,N_threads,Total_HS06,Err_Total_HS06,Avg_HS06,Err_Avg_HS06,CPU(%)';
	$header .= ",$_,Err_$_" foreach sort keys %alternative_coefficients;
	print "$header\n";
}
########################################################################
#                                                                      #
#   Build threaded result                                              #
#                                                                      #
########################################################################
sub Build_threaded_result {
	my $n_thr = scalar @_;
	# Simple way, make an average of HEPSPECS
	my @avg_array;
	my @err_array;
	my @e_array;
	my @cpu_array;
	foreach (@_){
	  	push(@avg_array, $_->{HEPSPEC_core});
		push(@err_array, $_->{HEPSPEC_core_error});
		push(@e_array, $_->{ELAPSED});
		push(@cpu_array, $_->{CPU});
	}
	my $e_avg = average(@e_array);
	my $e_stddev = std_dev($e_avg, @e_array);
	Print_debug("Avg(elapsed)=$e_avg, Std_dev(elapsed)=$e_stddev");
	my ($total, $total_err) = Get_HEPSPEC06($n_thr, $e_avg, $e_stddev);
	my $average = Truncate(average(@avg_array));
	my $average_stddev = Truncate(std_dev($average, @avg_array));
        # Cuadrature sum of syst + stat. errors
	my $average_err = Truncate(sqrt($average_stddev * $average_stddev + max(@err_array)*max(@err_array)));
	my $cpu_percentage = Truncate(average(@cpu_array));
	$elapsed_single = $e_avg if $n_thr == 1;
	my $line = "$hostname,$n_thr,$total,$total_err,$average,$average_err,$cpu_percentage";
	$line .= ',' . Build_alternative($_, $n_thr, $e_avg, $e_stddev) foreach sort keys %alternative_coefficients;
	print "$line\n";
}
########################################################################
#                                                                      #
#   Sub Threaded_runs                                                  #
#                                                                      #
########################################################################
sub Threaded_runs {
	my @runs;
	if ( defined $multi ){
		@runs = Get_processor_runs();
		if (defined $max_instances and $max_instances < max(@runs)){
			# The limit itself is always the last run
			@runs = ((grep { $_ < $max_instances } @runs), $max_instances);
		}
        }
        elsif (defined $single) {
		@runs = (1);
	}
	else {
	# Default behaviour is to run only one instance
		@runs = (1);
	}
	unless ($noheader){
		Print_threaded_result_header();
	}
	foreach my $run (@runs){
		Build_threaded_result(Run_instances($run));
	}
}
########################################################################
#                                                                      #
#   Sub Run_instances                                                  #
#   argument: number of simultaneous instances                         #
#                                                                      #
########################################################################
sub Run_instances {
	my $run = shift;
	my @threaded_result_run;
	Print_debug("Running simultaneously on $run threads...");
	my @threads_run;
	for (my $thr_id=0; $thr_id!=$run; $thr_id++){
		my $thr = threads->create(sub{Run_rubik()});
		push(@threads_run, $thr);
	}
	# Let us wait for the results
	foreach (@threads_run){
		push(@threaded_result_run, $_->join());
	}
	# A failed instance would look like a very fast one, so there is
	# no result unless all of them finished. More would also fail
	my @failures = grep { defined } map { $_->{FAILURE} } @threaded_result_run;
	if (@failures){
		Print_error(scalar(@failures) . " of $run instances failed, no result for them: $failures[0]");
	}
	return @threaded_result_run;
}
########################################################################
#                                                                      #
#   Sub Calibrate                                                      #
#   Compares the elapsed time with the known score of this machine and #
#   adds the coefficient to the calibration file                       #
#                                                                      #
########################################################################
sub Calibrate {
	my $run = $scale_uses_all_cpus{$calibrate_scale} ? Get_processors() : 1;
	my $cores = Get_cores();
	Print_error("$calibrate_scale needs a machine with several cores") if $calibrate_scale =~ /M$/ and $cores < 2;
	my $elapsed = average(map { $_->{ELAPSED} } Run_instances($run));
	my $coefficient = Truncate($calibrate_score / $run * $elapsed);
	my ($cpu) = `/bin/grep -m1 '^model name' /proc/cpuinfo` =~ /:\s*(.*)$/m;
	$cpu = 'unknown' unless defined $cpu;
	$cpu =~ s/[,"]/ /g;
	my ($day, $month, $year) = (localtime())[3,4,5];
	my $date = sprintf('%04d-%02d-%02d', $year+1900, $month+1, $day);
	my $is_new = ! -s $calibration_file;
	open(my $file, '>>', $calibration_file) or Print_error("The file $calibration_file can not be written: $!");
	print $file "$calibration_header\n" if $is_new;
	my $line = join(',', $calibrate_scale, $calibrate_score, $run, Truncate($elapsed), $coefficient, $cpu, $cores, $date);
	print $file "$line\n";
	close($file) or Print_error("The file $calibration_file can not be written: $!");
	print "$calibration_header\n" unless $noheader;
	print "$line\n";
}
########################################################################
#                                                                      #
#   Sub Get_cores                                                      #
#   Returns the number of physical cores, without hyper-threading      #
#                                                                      #
########################################################################
sub Get_cores {
	my ($package, %cores) = (0);
	open(my $file, '<', '/proc/cpuinfo') or return Get_processors();
	while (my $line = <$file>){
		$package = $1 if $line =~ /^physical id\s*:\s*(\d+)/;
		$cores{"$package $1"} = 1 if $line =~ /^core id\s*:\s*(\d+)/;
	}
	close($file);
	# Some virtual machines and architectures do not tell the cores
	return scalar(keys %cores) || Get_processors();
}
########################################################################
#                                                                      #
#   Sub Get_alternative_coefficients                                   #
#   Reads the calibration file and prepares each scale                 #
#                                                                      #
########################################################################
sub Get_alternative_coefficients {
	open(my $file, '<', $calibration_file) or Print_error("--alternative needs the file $calibration_file, made by --calibrate");
	my (%measured, %cores);
	while (my $line = <$file>){
		chomp($line);
		next if $line eq $calibration_header or $line =~ /^\s*$/;
		my ($scale, $score, $run, $elapsed, $coefficient, $cpu, $n_cores) = split(/,/, $line);
		if (! defined $n_cores or $n_cores !~ /^[1-9]\d*$/ or ! exists $scale_uses_all_cpus{$scale} or $coefficient !~ /^\d+(\.\d+)?$/ or $coefficient == 0){
			Print_error("Wrong line $. in $calibration_file");
		}
		Print_error("Wrong line $. in $calibration_file, a multi-core score needs several cores") if $scale =~ /M$/ and $n_cores < 2;
		push(@{$measured{$scale}{$cpu}}, $coefficient);
		$cores{$cpu} = $n_cores;
	}
	close($file);
	Print_error("There are no calibrations in $calibration_file") unless %measured;
	# Every CPU model counts once
	foreach my $models (values %measured){
		$_ = average(@$_) foreach values %$models;
	}
	my %coefficients;
	foreach my $scale (grep { ! /M$/ } keys %measured){
		if ($scale_uses_all_cpus{$scale}){
			my @models = values %{$measured{$scale}};
			my $average = average(@models);
			$coefficients{$scale} = {COEFFICIENT => $average, ERROR => Deviation($average, 1, @models)/$average};
		}
		else {
			$coefficients{$scale} = Fit_cores($measured{$scale}, $measured{$scale . 'M'}, \%cores);
		}
	}
	foreach my $scale (grep { /M$/ } keys %measured){
		(my $single = $scale) =~ s/M$//;
		foreach my $cpu (keys %{$measured{$scale}}){
			Print_error("The calibration $scale needs also $single for the same CPU: $cpu") unless exists $measured{$single}{$cpu};
		}
	}
	return %coefficients;
}
########################################################################
#                                                                      #
#   Sub Fit_cores                                                      #
#   One curve for all the CPUs, where P are the physical cores      #
#   and t the time of one instance:                                    #
#     single-core score = A * P^Q / t                                  #
#     score of n cores  = single-core score * n^S                      #
#   P^Q corrects the differences between desktops and servers. Q is 0  #
#   with less than 3 models                                            #
#                                                                      #
########################################################################
sub Fit_cores {
	my ($single, $multi, $cores) = @_;
	my @cpus = sort keys %$single;
	my @x = map { log($cores->{$_}) } @cpus;
	my @y = map { log($single->{$_}) } @cpus;
	my ($x_avg, $y_avg) = (average(@x), average(@y));
	my ($sxx, $sxy, $slope) = (0, 0, 0);
	foreach my $i (0 .. $#cpus){
		$sxx += ($x[$i] - $x_avg)**2;
		$sxy += ($x[$i] - $x_avg)*($y[$i] - $y_avg);
	}
	my $with_slope = @cpus > 2 && $sxx > 0;
	$slope = $sxy/$sxx if $with_slope;
	my $constant = $y_avg - $slope*$x_avg;
	my @residuals = map { $y[$_] - $constant - $slope*$x[$_] } 0 .. $#cpus;
	my %fit = (CONSTANT => $constant, SLOPE => $slope, ERROR => Deviation(0, $with_slope ? 2 : 1, @residuals), EXPONENT => 1, EXPONENT_ERROR => 0);
	# The time is the same in both scores, so it disappears
	my @exponents = map { log($multi->{$_}/$single->{$_})/log($cores->{$_}) } grep { exists $single->{$_} } keys %{$multi || {}};
	if (@exponents){
		$fit{EXPONENT} = average(@exponents);
		$fit{EXPONENT_ERROR} = @exponents > 1 ? Deviation($fit{EXPONENT}, 1, @exponents) : 0;
	}
	return \%fit;
}
########################################################################
#                                                                      #
#   Sub Deviation                                                      #
#   arguments: average, number of fitted parameters and values         #
#   Returns the standard deviation. It is unknown without more values  #
#   than parameters. Then it is the relative error of the HS06         #
#   coefficient, as a minimum                                          #
#                                                                      #
########################################################################
sub Deviation {
	my ($average, $parameters, @values) = @_;
	my ($coef, $coef_error) = @{Get_coefficients()};
	return ($average || 1) * $coef_error / $coef unless @values > $parameters;
	my $sum = 0;
	$sum += ($_ - $average)**2 foreach @values;
	return sqrt($sum/(@values - $parameters));
}
########################################################################
#                                                                      #
#   Sub Build_alternative                                              #
#   Result of the run and its error in an alternative scale, separated #
#   by a comma                                                         #
#                                                                      #
########################################################################
sub Build_alternative {
	my ($scale, $n, $e, $e_stddev) = @_;
	my $fit = $alternative_coefficients{$scale};
	my ($value, $relative_error);
	if ($scale_uses_all_cpus{$scale}){
		$value = $n * $fit->{COEFFICIENT} / $e;
		$relative_error = sqrt($fit->{ERROR}**2 + ($e_stddev/$e)**2);
	}
	else {
		# The limit is the number of physical cores. Hyper-threading and
		# more instances than CPUs do not add anything
		my $cores = Get_cores();
		my $used = min($n, $cores);
		$value = exp($fit->{CONSTANT} + $fit->{SLOPE}*log($cores)) / $elapsed_single * $used**$fit->{EXPONENT};
		$relative_error = sqrt($fit->{ERROR}**2 + ($fit->{EXPONENT_ERROR}*log($used))**2);
	}
	return Truncate($value) . ',' . Truncate($value * $relative_error);
}
########################################################################
#                                                                      #
#   Sub Run_rubik                                                      #
#                                                                      #
########################################################################
sub Run_rubik{
	# The timer is the one of bash, to not depend on the package time. With
	# LC_ALL=C the decimal separator is always a point
	my $format = '%2R;%2U;%2S;%P';
	my $timer = qq(TIMEFORMAT="$format"; exec 4>&2; { time "\$@" 2>&4 3>&- 4>&-; } 2>&3);
	my $command_string = 'LC_ALL=C /usr/bin/env bash -c ' . Quote($timer) . ' bash ' . Quote($executable);
	if (defined $output){
		$command_string .= ' -o ' . Quote($output);
	}
	else {
		$command_string .= qq( -c);
	}
	$command_string .= qq( -q 15 $redirection);
	Print_debug("Ready to execute: $command_string");
#	my $randsleep = 1 + rand(1);
	my $command = `$command_string`;
	my $status = $? >> 8;
	Print_debug($format);
	chomp($command);
	Print_debug($command);
	if ($status){
		# As in any shell, over 128 it is the number of a signal
		my $reason = $status > 128 ? 'Command terminated by signal ' . ($status - 128) : 'Command failed';
		return {FAILURE => "$reason (exit status $status)"};
	}
	# Opening the result
	my ($e, $u, $s, $cpu_percentage) = $command =~ /^([\d.]+);([\d.]+);([\d.]+);(\d+)(?:\.\d+)?$/m;
	if (! $e){
		return {FAILURE => "unexpected measurement of time '$command'"};
	}
	my ($HEPSPEC06_core, $HEPSPEC06_core_error) = Get_HEPSPEC06(1, $e, 0);
	# The output
	my %result = (HOSTNAME => $hostname, HEPSPEC_core => $HEPSPEC06_core, HEPSPEC_core_error => $HEPSPEC06_core_error, USER=> $u, ELAPSED => $e, SYSTEM=>$s, CPU => $cpu_percentage);
	return \%result;
}
########################################################################
#                                                                      #
#   Sub Get_HEPSPEC06                                                  #
#   arguments: number of instances, average and standard deviation of  #
#   their elapsed times                                                #
#                                                                      #
########################################################################
sub Get_HEPSPEC06{
	my ($n, $e, $e_stddev) = @_;
	my $coef = Get_coefficients();
        my $coef_value = $coef->[0];
        my $coef_error = $coef->[1];
        my $HEPSPEC06 = ($n * $coef_value) / $e;
        my $HEPSPEC06_error_sist = $n * $coef_error / $e;
	my $HEPSPEC06_error_stat = $n * $coef_value / ($e*$e) * $e_stddev;
	my $HEPSPEC06_error = sqrt($HEPSPEC06_error_sist*$HEPSPEC06_error_sist + $HEPSPEC06_error_stat*$HEPSPEC06_error_stat);
	return (Truncate($HEPSPEC06), Truncate($HEPSPEC06_error));
}
########################################################################
#                                                                      #
#   Sub Get_coefficient                                                #
#                                                                      #
########################################################################
sub Get_coefficients{
	# The Benchmark formula for equivalence to HEPSPEC06/core
	# $HEPSPEC06_core = coefficient / elapsed_time, where coef = 729 and err_coef = 9, according to the last fit
	my @coef=(729,9);
	return \@coef;
}
########################################################################
#                                                                      #
#   Sub Print_version                                                  #
#                                                                      #
########################################################################
sub Print_version{
	Print_output("Benchmark Rubik_2^3, an estimation of HEPSPEC06/core, version $code_version");
	exit;
}
########################################################################
#                                                                      #
#   Sub Print_license                                                  #
#                                                                      #
########################################################################
sub Print_license{
        Print_output('Copyright 2011,2014,2024 Alejandro Lorca <alelorca@yahoo.es>

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at
http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
implied. See the License for the specific language governing
permissions and limitations under the License.');
	exit;
}
########################################################################
#                                                                      #
#   Sub Print_usage                                                    #
#   argument: exit status                                              #
#                                                                      #
########################################################################
sub Print_usage{
        my $exit_status = shift;
	if (! $exit_status){
		Print_output('Usage: benchmark_rubik.pl [OPTIONS]');
		Print_output('
 OPTIONS:
      --single            Run only one instance (default)
      --multi             Run it multiple times in multithreaded mode for scalability
      --max-instances=N   Limit of simultaneous instances for --multi. Each one
                          needs about 400 MiB of RAM (default: 4 per CPU)
      --noheader          Do not print header line
      --output=FILE       Generate result file for Rubik_2^3 configuration universe
                          (writing it takes time, so the result is lower)
      --calibrate=SCALE:SCORE
                          Compare with the known score of this machine and add
                          the coefficient to calibration.csv. SCALE is HS23
                          (score of the complete machine), GB6 or GB7
                          (single-core score of Geekbench 6 or 7),
                          GB6M or GB7M (multi-core score, together with
                          the single-core one of the same machine)
      --alternative       Print also the estimations for the calibrated scales
      --debug             Debugging information
      --quiet             Do not print Rubik_2^3 output
 HELP and ABOUT:
  -v, --version           Version number of the programme.
  -l, --license           Credits and license.
  -h, --help              Print this help.');
	}
	else {
		print STDERR "Type benchmark_rubik.pl -h for help\n";
	}
	exit $exit_status;
}
########################################################################
#                                                                      #
#   Sub Print_output                                                   #
#                                                                      #
########################################################################
sub Print_output{
	my $output_message = shift;
	print STDOUT "$output_message\n";
}
########################################################################
#                                                                      #
#   Sub Print_error                                                    #
#                                                                      #
########################################################################
sub Print_error{
	my $error_message = shift;
	print STDERR "Error: $error_message\n";
	exit 1;
}
########################################################################
#                                                                      #
#   Sub Quote                                                          #
#   Protects an argument from the shell                                #
#                                                                      #
########################################################################
sub Quote{
	my $argument = shift;
	$argument =~ s/'/'\\''/g;
	return "'$argument'";
}
########################################################################
#                                                                      #
#   Sub Print_debug                                                    #
#                                                                      #
########################################################################
sub Print_debug{
        my $output_message = shift;
	my $date = localtime();
        print STDERR "[DEBUG, $date]: $output_message\n" if defined $debug;
}
########################################################################
#                                                                      #
#   Sub Truncate                                                       #
#   argument: exit status                                              #
#                                                                      #
########################################################################
sub Truncate {
	my $value = shift;
	return int($value*100 + .5 * ($value <=> 0))/100;
}

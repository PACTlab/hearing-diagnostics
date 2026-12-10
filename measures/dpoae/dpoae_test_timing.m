%% DPOAE_TEST_TIMING  Does dpoae_timing_check recover a known delay?
%
% Builds a swept stimulus, then a synthetic recording of f1, f2 and a small
% DP (the distortion-source part, whose phase follows 2*phi1 - phi2), all
% delayed by a known number of samples, with noise, 12 trials. Saves it as
% a run file and runs dpoae_timing_check on it.
%
%   delay 0 samples    -> best shift ~0, no loss, delay estimates ~0
%   delay 60 samples   -> best shift ~60, clear loss at zero shift, both
%                         phase-slope estimates ~60, and the DP's
%                         signal-to-noise better at the right shift
%
% Nothing else is touched; the run files go to a temp folder.

clear; close all;
cfg = config_load();
results = cell(0, 2);

dp = dpoae_default_params();
dp.stim_type  = 'swept';
dp.min_f2_hz  = 1000;
dp.max_f2_hz  = 8000;
dp.speed      = 2;
dp.trials     = 12;

[so, si] = dpoae_make_stimulus(dp);
fs  = dp.fs;
n   = numel(so.ch1);
ref = cfg.calibration.ref_peak;

phi1 = 2 * pi * si.phi1_inst(:)';
phi2 = 2 * pi * si.phi2_inst(:)';
dp_wave = cos(2 * phi1 - phi2 + 0.7);          % distortion-source DP, arbitrary phase

tmp = fullfile(tempdir, sprintf('dpoae_test_timing_%s', datestr(now, 'yyyymmdd_HHMMSS')));
mkdir(tmp);

for tau = [0 60]

    rs = RandStream('mt19937ar', 'Seed', 7 + tau);
    lag = @(x) [zeros(1, tau), x(1:end - tau)];

    clean = 1e-3 * lag(so.ch1(:)' / ref) + 1e-3 * lag(so.ch2(:)' / ref) + 5e-5 * lag(dp_wave);
    trials = repmat(clean, dp.trials, 1) + 5e-4 * randn(rs, dp.trials, n);

    run.params = dp;
    run.data.trials    = trials;
    run.data.stim_info = si;
    f = fullfile(tmp, sprintf('synthetic_DPOAE_tau%03d.mat', tau));
    save(f, 'run');

    fprintf('\n=== Synthetic recording, delay %d samples (%.2f ms) ===', tau, 1000 * tau / fs);
    o = dpoae_timing_check(f, struct('plot', false));

    if tau == 0
        results(end+1, :) = {'delay 0: best shift within 1 sample', abs(o.best_shift_samples) <= 1};
        results(end+1, :) = {'delay 0: no loss at zero shift (< 0.3 dB)', o.loss_at_zero_db < 0.3};
        results(end+1, :) = {'delay 0: phase-slope delay within 4 samples', ...
            abs(o.delay_f1_samples) <= 4 && abs(o.delay_f2_samples) <= 4};
    else
        results(end+1, :) = {'delay 60: best shift within 2 samples of 60', abs(o.best_shift_samples - tau) <= 2};
        results(end+1, :) = {'delay 60: clear loss at zero shift (> 1.5 dB)', o.loss_at_zero_db > 1.5};
        results(end+1, :) = {'delay 60: phase-slope delay within 5 samples of 60', ...
            abs(o.delay_f1_samples - tau) <= 5 && abs(o.delay_f2_samples - tau) <= 5};
        results(end+1, :) = {'delay 60: DP SNR better at the right shift than at zero', ...
            o.snr_dp_best_db > o.snr_dp_zero_db && abs(o.best_dp_shift_samples - tau) <= 4};
    end
end

rmdir(tmp, 's');

fprintf('\n\n==== Summary ====\n');
for k = 1:size(results, 1)
    if results{k, 2}, s = 'PASS'; else, s = 'FAIL'; end
    fprintf('  [%s] %s\n', s, results{k, 1});
end
fprintf('  %d of %d passed\n', sum([results{:, 2}]), size(results, 1));

function [res, done] = dpoae_discrete_analysis(trials, t, f1_hz, f2_hz, params)
% DPOAE_DISCRETE_ANALYSIS  DP, primaries and noise floor for one discrete f2.
%
% Called after each trial with every trial so far at this f2.
%
% METHOD: least-squares fit of f1, f2 and 2f1-f2 at their exact
% frequencies, over the steady-state part of the trial average (ramps and
% 5 ms either side excluded), with a Hann taper. This is the swept
% analysis with the frequencies held fixed, so discrete points and a sweep
% through the same f2 are directly comparable.
%
% NOISE FLOOR: the same fit at frequencies either side of the DP, offset
% by NOISE_BINS steps of the window's resolution (fs / window length).
% Each noise frequency is fitted together with f1, f2 and the DP, so none
% of them can leak into it; 3 steps is far enough out that the fits stay
% well conditioned. The noise floor is the mean of those magnitudes.
%
% ARTIFACTS: from 3 trials on, a trial is left out of the average when its
% residual (the trial with f1 and f2 fitted out) is more than 3 robust
% SDs above the median residual of the trials so far.
%
% Inputs:
%   trials  [n_trials x n_samples] mic volts at the RZ6 input
%   t       [1 x n_samples] seconds, stim_info.t from dpoae_make_stimulus
%   f1_hz, f2_hz  the primaries
%   params  uses .fs .rise_fall_ms .VtoSPL .auto_stop .trials
%           .minTrials .maxTrials .SNRcriterion
%
% Outputs:
%   res   .freq_f1 .freq_f2 .freq_dp   Hz
%         .f1_amp_dB .f2_amp_dB .dp_amp_dB .noise_amp_dB
%                    dB re 20 uPa RMS (the same convention as the
%                    requested levels)
%         .SNR       dp_amp_dB - noise_amp_dB
%         .dp_phase_rad   DP phase re the stimulus phases (cosine)
%         .n_trials .n_rejected .window_ms
%   done  true when the trial count or auto-stop criterion is met

NOISE_BINS = [-5 -4 -3 3 4 5];

fs   = params.fs;
n_tr = size(trials, 1);
n    = size(trials, 2);

skip = round((params.rise_fall_ms + 5) / 1000 * fs);
idx  = (skip + 1):(n - skip);
if numel(idx) < round(0.02 * fs)
    error('dpoae_discrete_analysis:tooShort', ...
        ['Only %.1f ms between the ramps to analyse. Lengthen the ' ...
         'duration or shorten the ramps.'], numel(idx) / fs * 1000);
end

tw   = t(idx);
tw   = tw(:);
M    = numel(idx);
w    = hanning(M);
f_dp = 2 * f1_hz - f2_hz;
df   = fs / M;

X = trials(:, idx).';                         % M x n_trials

%% --- Artifact rejection on the residual ---

Bp    = basis([f1_hz f2_hz], tw, w);
resid = zeros(1, n_tr);
for k = 1:n_tr
    y        = X(:, k) .* w;
    resid(k) = sqrt(mean((y - Bp * (Bp \ y)).^2));
end

keep = true(1, n_tr);
if n_tr >= 3
    med = median(resid);
    rsd = 1.4826 * median(abs(resid - med));
    if rsd > 0
        keep = resid <= med + 3 * rsd;
    end
end

%% --- Fit the average ---

avg = mean(X(:, keep), 2) .* w;

B = basis([f1_hz f2_hz f_dp], tw, w);
c = B \ avg;
A = complex(c(1:2:end), c(2:2:end));         % f1, f2, DP

noise_mag = zeros(1, numel(NOISE_BINS));
for j = 1:numel(NOISE_BINS)
    Bn = [basis(f_dp + NOISE_BINS(j) * df, tw, w), B];
    cn = Bn \ avg;
    noise_mag(j) = abs(complex(cn(1), cn(2)));
end

toDb = @(a) 20 * log10(a * params.VtoSPL / sqrt(2));

res.freq_f1      = f1_hz;
res.freq_f2      = f2_hz;
res.freq_dp      = f_dp;
res.f1_amp_dB    = toDb(abs(A(1)));
res.f2_amp_dB    = toDb(abs(A(2)));
res.dp_amp_dB    = toDb(abs(A(3)));
res.noise_amp_dB = toDb(mean(noise_mag));
res.SNR          = res.dp_amp_dB - res.noise_amp_dB;
res.dp_phase_rad = angle(A(3));
res.n_trials     = n_tr;
res.n_rejected   = nnz(~keep);
res.window_ms    = M / fs * 1000;

%% --- Stop criterion ---

if params.auto_stop
    done = (n_tr >= params.minTrials && res.SNR >= params.SNRcriterion) || ...
           n_tr >= params.maxTrials;
else
    done = n_tr >= params.trials;
end

end

function B = basis(f, tw, w)
% Tapered cos / -sin pair per frequency, the same model as the swept
% analysis: y = a cos(phi) - b sin(phi), amplitude |a + jb|.
B = zeros(numel(tw), 2 * numel(f));
for i = 1:numel(f)
    ph = 2 * pi * f(i) * tw;
    B(:, 2*i - 1) =  cos(ph) .* w;
    B(:, 2*i)     = -sin(ph) .* w;
end
end

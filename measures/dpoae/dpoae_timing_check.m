function out = dpoae_timing_check(run_file, opts)
% DPOAE_TIMING_CHECK  Is a saved swept DPOAE recording lined up in time
% with the stimulus?
%
% The online analysis fits the recording against the NOMINAL stimulus
% phases. If the recording is late by tau, a primary whose frequency is
% changing at f'(t) is fitted at a frequency that is wrong by tau*f'(t),
% and across a 250 ms window that is enough to cost several dB. This
% re-analyzes a saved run to find out how late the recording really is.
%
% Two independent estimates of the delay:
%   1. Shift scan   the recording is slid against the stimulus, one sample
%                   at a time, and the shift that makes f1 and f2 largest
%                   is the delay.
%   2. Phase slope  each fitted f1/f2 coefficient carries the phase
%                   -2*pi*f*tau, so the slope of phase against frequency
%                   gives tau directly.
% They should agree. Both are measured AFTER the delay compensation that
% tdt_play_record already applied (delayComp), so the result is the
% error left in tdt.ADdelay, plus any acoustic and filter delay.
%
% Also reported: the DP's signal-to-noise at each shift and for several
% window lengths, to separate a timing problem from a plain lack of signal.
%
% Usage:  out = dpoae_timing_check('path/to/..._DPOAE_..._run003.mat');
%
% opts (all optional):
%   .max_shift_samples  scan +/- this many samples          (default 120)
%   .n_windows          analysis windows for the scan       (default 48)
%   .n_windows_phase    windows for the phase slope         (default 200)
%   .window_ms          window length                       (default params.windowDuration_ms)
%   .window_scan_ms     window lengths to compare           (default [62.5 125 250 500])
%   .plot               draw the figure                     (default true)
%
% Output out:
%   .best_shift_samples   shift that maximizes f1 and f2 (response is LATE
%                         by this many samples; remove that many more)
%   .best_shift_ms
%   .loss_at_zero_db      how much smaller f1/f2 are at zero shift
%   .delay_f1_samples, .delay_f2_samples   phase-slope estimates
%   .delay_r2             quality of those line fits
%   .best_dp_shift_samples, .snr_dp_zero_db, .snr_dp_best_db
%   .window_ms, .snr_dp_by_window_db

if nargin < 1 || isempty(run_file)
    [f, p] = uigetfile('*DPOAE*.mat', 'Select a swept DPOAE run');
    if isequal(f, 0)
        out = [];
        return
    end
    run_file = fullfile(p, f);
end
if nargin < 2 || isempty(opts)
    opts = struct();
end

S  = load(run_file, 'run');
r  = S.run;
P  = r.params;
D  = r.data;
si = D.stim_info;

if ~isfield(si, 'phi1_inst')
    error('dpoae_timing_check:notSwept', 'This run has no swept-stimulus phase information.');
end

max_shift  = getOpt(opts, 'max_shift_samples', 120);
n_win      = getOpt(opts, 'n_windows',         48);
n_win_ph   = getOpt(opts, 'n_windows_phase',   200);
win_ms     = getOpt(opts, 'window_ms',         P.windowDuration_ms);
scan_ms    = getOpt(opts, 'window_scan_ms',    [62.5 125 250 500]);
show_plot  = getOpt(opts, 'plot',              true);

fs = P.fs;

tr = D.trials;
tr = tr(any(tr ~= 0, 2), :);                 % drop trials that never ran
if isempty(tr)
    error('dpoae_timing_check:noData', 'The run has no recorded trials.');
end
avg = mean(tr, 1);                           % coherent average, as the online analysis does

t     = si.t(:)';
phi1  = 2 * pi * si.phi1_inst(:)';
phi2  = 2 * pi * si.phi2_inst(:)';
phidp = 2 * phi1 - phi2;
nearm = P.noisefreqs_multiplier;

vts = 1;
if isfield(P, 'VtoSPL'), vts = P.VtoSPL; end
dB = @(a) 20 * log10(a * vts);

fprintf('\nDPOAE timing check: %s\n', run_file);
fprintf('  %d trials, %d samples, window %.0f ms\n', size(tr, 1), numel(avg), win_ms);

%% --- 1. Shift scan ---

[~, tf] = windowCenters(P, si, n_win);
W = buildWindows(t, tf, win_ms / 1000, phi1, phi2, phidp, nearm, true);
mid = centralWindows(W);

shifts = -max_shift:max_shift;
m_f1 = NaN(size(shifts));  m_f2 = m_f1;  m_dp = m_f1;  m_snr = m_f1;
for i = 1:numel(shifts)
    R = evalWindows(W, shiftSignal(avg, shifts(i)));
    m_f1(i)  = median(dB(abs(R.c1(mid))), 'omitnan');
    m_f2(i)  = median(dB(abs(R.c2(mid))), 'omitnan');
    m_dp(i)  = median(dB(abs(R.cdp(mid))), 'omitnan');
    m_snr(i) = median(dB(abs(R.cdp(mid))) - dB(R.nz(mid)), 'omitnan');
end

[~, ib] = max(m_f1 + m_f2);
[~, i0] = min(abs(shifts));
[~, id] = max(m_snr);
best_shift   = shifts(ib);
loss_at_zero = ((m_f1(ib) + m_f2(ib)) - (m_f1(i0) + m_f2(i0))) / 2;

%% --- 2. Phase slope ---

[fph, tph] = windowCenters(P, si, n_win_ph);
Wp  = buildWindows(t, tph, win_ms / 1000, phi1, phi2, phidp, nearm, false);
Rp  = evalWindows(Wp, avg);
midp = centralWindows(Wp);

[d1, r2_1, ph1] = delayFromPhase(Rp.c1, fph / P.ratio, midp, fs);
[d2, r2_2, ph2] = delayFromPhase(Rp.c2, fph,            midp, fs);

%% --- 3. DP signal-to-noise against window length ---

snr_w = NaN(size(scan_ms));
for i = 1:numel(scan_ms)
    [~, tw] = windowCenters(P, si, n_win);
    Ww = buildWindows(t, tw, scan_ms(i) / 1000, phi1, phi2, phidp, nearm, true);
    Rw = evalWindows(Ww, avg);
    mw = centralWindows(Ww);
    snr_w(i) = median(dB(abs(Rw.cdp(mw))) - dB(Rw.nz(mw)), 'omitnan');
end

%% --- Report ---

fprintf('\n  Shift scan (positive = the recording is LATE):\n');
fprintf('    f1 and f2 are largest at a shift of %+d samples (%+.2f ms)\n', ...
    best_shift, 1000 * best_shift / fs);
fprintf('    at zero shift they are %.1f dB below that\n', loss_at_zero);
fprintf('  Phase slope:\n');
fprintf('    delay from f1: %+.1f samples (%+.2f ms), line fit R^2 %.2f\n', d1, 1000 * d1 / fs, r2_1);
fprintf('    delay from f2: %+.1f samples (%+.2f ms), line fit R^2 %.2f\n', d2, 1000 * d2 / fs, r2_2);
fprintf('  DP signal-to-noise (median over the sweep):\n');
fprintf('    at zero shift %.1f dB; best %.1f dB at a shift of %+d samples\n', ...
    m_snr(i0), m_snr(id), shifts(id));
fprintf('    by window length:');
for i = 1:numel(scan_ms)
    fprintf('  %g ms: %.1f dB', scan_ms(i), snr_w(i));
end
fprintf('\n');

fprintf('\n  Reading it:\n');
if abs(best_shift) <= 3 && loss_at_zero < 0.5
    fprintf('    Timing is fine: f1 and f2 are already best aligned at zero shift.\n');
    fprintf('    A delay this small cannot hide a DP. Look at the signal instead\n');
    fprintf('    (trial count, probe seal, levels) or at the window length above.\n');
else
    fprintf('    The recording is %+d samples (%+.2f ms) late AFTER delay compensation.\n', ...
        best_shift, 1000 * best_shift / fs);
    fprintf('    Remove that many more samples: tdt.ADdelay should be about %+d larger.\n', best_shift);
    if abs(d1 - d2) > 5
        fprintf('    f1 and f2 disagree by %.1f samples, so the delay is not a single\n', abs(d1 - d2));
        fprintf('    constant (check the filter method''s delay, or a frequency-dependent path).\n');
    end
end
if m_snr(id) - m_snr(i0) > 3 && abs(shifts(id) - best_shift) > 5
    fprintf('    The DP prefers a different shift than the primaries (%+d vs %+d samples):\n', ...
        shifts(id), best_shift);
    fprintf('    its own latency, not the measurement chain, is moving it.\n');
end

%% --- Figure ---

if show_plot
    figure('Name', 'dpoae_timing_check', 'Color', 'w', 'Position', [100 100 1100 380]);

    subplot(1, 3, 1); hold on;
    plot(shifts, m_f1, 'Color', [0.10 0.15 0.45], 'LineWidth', 1.5);
    plot(shifts, m_f2, 'Color', [0.55 0.05 0.10], 'LineWidth', 1.5);
    plot(shifts, m_dp, 'Color', [0.2 0.5 0.2],    'LineWidth', 1.5);
    xline(0, 'k:');  xline(best_shift, 'k--');
    xlabel('shift (samples)'); ylabel('median amplitude (dB)');
    legend('f1', 'f2', 'DP', 'Location', 'best'); title('Shift scan'); grid on; box on;

    subplot(1, 3, 2); hold on;
    plot(fph / P.ratio / 1e3, ph1, '.', 'Color', [0.10 0.15 0.45]);
    plot(fph / 1e3,           ph2, '.', 'Color', [0.55 0.05 0.10]);
    xlabel('frequency (kHz)'); ylabel('unwrapped phase (rad)');
    legend('f1', 'f2', 'Location', 'best'); title('Phase against frequency'); grid on; box on;

    subplot(1, 3, 3); hold on;
    plot(shifts, m_snr, 'Color', [0.2 0.5 0.2], 'LineWidth', 1.5);
    xline(0, 'k:');  xline(best_shift, 'k--');
    xlabel('shift (samples)'); ylabel('median DP SNR (dB)');
    title('DP signal-to-noise'); grid on; box on;
end

%% --- Output ---

out.best_shift_samples    = best_shift;
out.best_shift_ms         = 1000 * best_shift / fs;
out.loss_at_zero_db       = loss_at_zero;
out.delay_f1_samples      = d1;
out.delay_f2_samples      = d2;
out.delay_r2              = [r2_1 r2_2];
out.best_dp_shift_samples = shifts(id);
out.snr_dp_zero_db        = m_snr(i0);
out.snr_dp_best_db        = m_snr(id);
out.window_ms             = scan_ms;
out.snr_dp_by_window_db   = snr_w;
out.shifts                = shifts;
out.f1_db                 = m_f1;
out.f2_db                 = m_f2;
out.dp_db                 = m_dp;
out.snr_db                = m_snr;

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function [freq_f2, t_freq] = windowCenters(P, si, n)
% Window centres, exactly as dpoae_online_analysis places them.
if P.sweepDirection == -1
    f_start = P.max_f2_hz;  f_end = P.min_f2_hz;
else
    f_start = P.min_f2_hz;  f_end = P.max_f2_hz;
end
if strcmp(P.scale, 'log')
    freq_f2 = 2 .^ linspace(log2(f_start), log2(f_end), n);
    t_freq  = log2(freq_f2 / f_start) / P.speed + si.buffdur;
else
    freq_f2 = linspace(f_start, f_end, n);
    t_freq  = (freq_f2 - f_start) / P.speed + si.buffdur;
end
end

function W = buildWindows(t, t_freq, wdur, phi1, phi2, phidp, nearm, with_noise)
% Precompute the fitting matrices once; only the data changes with shift.
n = numel(t_freq);
c = cell(1, n);
W = struct('win', c, 'tp', c, 'Pdp', c, 'Pf1', c, 'Pf2', c, 'Pn', c);
for k = 1:n
    win = find(t > t_freq(k) - wdur/2 & t < t_freq(k) + wdur/2);
    if numel(win) < 16
        continue
    end
    tp = 0.5 * (1 - cos(2 * pi * (1:numel(win)) / (numel(win) + 1)));   % hanning
    W(k).win = win;
    W(k).tp  = tp;
    W(k).Pdp = pinv(fitModel(phidp(win), tp));
    W(k).Pf1 = pinv(fitModel(phi1(win),  tp));
    W(k).Pf2 = pinv(fitModel(phi2(win),  tp));
    if with_noise
        M = zeros(numel(win), 2 * numel(nearm));
        for m = 1:numel(nearm)
            M(:, 2*m - 1) = ( cos(nearm(m) * phidp(win)) .* tp)';
            M(:, 2*m)     = (-sin(nearm(m) * phidp(win)) .* tp)';
        end
        W(k).Pn = pinv(M);
    end
end
end

function M = fitModel(phi, tp)
M = [cos(phi) .* tp; -sin(phi) .* tp]';
end

function R = evalWindows(W, resp)
n = numel(W);
R.c1  = complex(NaN(1, n), NaN(1, n));
R.c2  = R.c1;
R.cdp = R.c1;
R.nz  = NaN(1, n);
for k = 1:n
    if isempty(W(k).win), continue, end
    x = (resp(W(k).win) .* W(k).tp)';
    a = W(k).Pf1 * x;   R.c1(k)  = complex(a(1), a(2));
    a = W(k).Pf2 * x;   R.c2(k)  = complex(a(1), a(2));
    a = W(k).Pdp * x;   R.cdp(k) = complex(a(1), a(2));
    if ~isempty(W(k).Pn)
        a  = W(k).Pn * x;
        np = complex(a(1:2:end), a(2:2:end));
        R.nz(k) = mean(abs(np));
    end
end
end

function idx = centralWindows(W)
% Windows with data, away from the ends of the sweep.
ok = find(~cellfun(@isempty, {W.win}));
n  = numel(W);
idx = ok(ok >= round(0.1 * n) & ok <= round(0.9 * n));
end

function y = shiftSignal(x, s)
% Positive s advances the recording by s samples (it was late).
if s >= 0
    y = [x(s+1:end), zeros(1, s)];
else
    y = [zeros(1, -s), x(1:end+s)];
end
end

function [delay_samples, r2, ph] = delayFromPhase(c, f, idx, fs)
% A pure delay tau gives a fitted phase of -2*pi*f*tau.
ph = unwrap(angle(c));
use = idx(abs(c(idx)) >= median(abs(c(idx)), 'omitnan'));
if numel(use) < 5
    delay_samples = NaN;  r2 = NaN;  return
end
p   = polyfit(f(use), ph(use), 1);
fit = polyval(p, f(use));
sst = sum((ph(use) - mean(ph(use))).^2);
r2  = 1 - sum((ph(use) - fit).^2) / max(sst, eps);
delay_samples = -p(1) / (2 * pi) * fs;
end

function v = getOpt(opts, name, default)
if isfield(opts, name) && ~isempty(opts.(name))
    v = opts.(name);
else
    v = default;
end
end

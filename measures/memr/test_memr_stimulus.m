function test_memr_stimulus()
% TEST_MEMR_STIMULUS  Stage 1 test: MEMR defaults, validation, swept stimulus.
%
% No hardware and no ear cal needed. Checks the stimulus against the
% original Make_sweptMEMR_stim:
%   0. Same layout and numbers as the original.
%   1. The defaults validate, and bad parameters are caught.
%   2. Sizes, click positions, click amplitude.
%   3. Elicitor: silent in baseline chunks and in every pad/click window
%      (plus the one extra masked sample the original has), a new noise
%      every trial, band-limited and flat, at the original's digital level.
%   4. The sweep: levels rise then fall, mirrored, covering the range.
%   5. Which burst is paired with which click (what analysis relies on).
%   6. Both stimuli pass through cal_apply_stimulus in 'atten' mode.
%   7. The file tag.

n_pass = 0;
n_fail = 0;

params   = memr_default_params();
cfg      = config_load();
ref_peak = cfg.calibration.ref_peak;

%% --- 0. Same layout as the original ---
% 8164 = 256 pad + 2048 click window + 5860 burst; 48 clicks per sweep;
% 5 baseline chunks. Values from running the original Make_sweptMEMR_stim.

section('0. Layout matches the original swept stimulus');
g0 = memr_stim_geometry(params);
check('chunk = 8164 samples',        g0.chunk_samps == 8164);
check('click window = 2048 samples', g0.click_win_samps == 2048);
check('click starts at sample 682',  g0.click_first_sample_in_win == 682);
check('burst = 5860 samples',        g0.burst_samps == 5860);
check('48 clicks per sweep (K = 24)', g0.n_sweep_chunks == 48 && g0.n_up_chunks == 24);
check('stimulus = 432692 samples',   g0.n_samples == 432692);

%% --- 1. Validation ---

section('1. Validation');
check('defaults validate', isempty(memr_validate_params(params)), memr_validate_params(params));

bad = params;  bad.click_cal_type = 'dB';
check('bad cal type caught', ~isempty(memr_validate_params(bad)));

bad = params;  bad.click_level = -5;
check('negative attenuation caught', ~isempty(memr_validate_params(bad)));

bad = params;  bad.elic_level_top = NaN;
check('blank (NaN) level caught', ~isempty(memr_validate_params(bad)));

bad = params;  bad.click_samps = 5000;
check('click longer than its window caught', ~isempty(memr_validate_params(bad)));

bad = params;  bad.total_duration_s = 0.05;
check('sweep with too few clicks caught', ~isempty(memr_validate_params(bad)));

bad = params;  bad.elic_fc = 1000;  bad.elic_bandwidth_hz = 4000;
check('elicitor band reaching 0 Hz caught', ~isempty(memr_validate_params(bad)));

bad = params;  bad.ThrowAway = -1;
check('negative ThrowAway caught', ~isempty(memr_validate_params(bad)));

bad = params;  bad.stim_type = 'discrete';
check('discrete reported as not built yet', ~isempty(memr_validate_params(bad)));

bad = rmfield(params, 'click_level');
check('missing field caught', ~isempty(memr_validate_params(bad)));

%% --- 2. Build the stimulus ---

section('2. Sizes and click');
params.trials = 4;
[stim_out, info] = memr_make_stimulus(params);
g  = info.geometry;
fs = params.fs;
n_cols = params.trials + params.ThrowAway;

fprintf('   chunk %d samples (%.2f ms), K = %d, %d chunks, %.2f s per trial\n', ...
    g.chunk_samps, 1000 * g.chunk_samps / fs, g.n_up_chunks, g.n_chunks, g.n_samples / fs);

check('ch1 is one column, n samples', isequal(size(stim_out.ch1), [g.n_samples 1]));
check('ch2 is n samples by (trials + ThrowAway)', isequal(size(stim_out.ch2), [g.n_samples n_cols]));
check('t is seconds, right length and step', ...
    numel(stim_out.t) == g.n_samples && abs(stim_out.t(2) - 1/fs) < 1e-12 && ...
    abs(stim_out.t(end) - (g.n_samples - 1) / fs) < 1e-9);

click = stim_out.ch1;
check('click amplitude is ref_peak', abs(max(click) - ref_peak) < 1e-12 && min(click) == 0);
check('click_samps nonzero samples per chunk', nnz(click) == params.click_samps * g.n_chunks);
on = false(g.n_samples, 1);
for c = 1:g.n_chunks
    on(info.click_onset(c) + (0:params.click_samps - 1)) = true;
end
check('clicks are exactly where click_onset says', isequal(click ~= 0, on));
check('click is inside its window in every chunk', ...
    all(info.click_onset >= info.click_win_start) && ...
    all(info.click_onset + params.click_samps - 1 <= info.click_win_start + g.click_win_samps - 1));

%% --- 3. Elicitor ---

section('3. Elicitor');
N = stim_out.ch2;

check('sweep top amplitude is ref_peak', abs(max(info.h) - ref_peak) < 1e-12);
fprintf('   elicitor peak %.3f (the original is not normalized to ref_peak)\n', max(abs(N(:))));

top_chunk = g.n_baseline + g.n_up_chunks;
% Noise rms is 0.1; the loudest burst's rms is 0.1 times the rms of the ramp over it.
idx_top  = (g.n_up_chunks - 1) * g.chunk_samps + g.pad_samps + g.click_win_samps + 1 + (1 : g.burst_samps - 1);
exp_rms  = 0.1 * sqrt(mean(info.h(idx_top) .^ 2));
fprintf('   loudest burst rms %.4f (expected %.4f from the ramp)\n', info.elic_top_rms_digital, exp_rms);
check('loudest burst has the rms the ramp predicts (within 1 dB)', ...
    abs(20 * log10(info.elic_top_rms_digital / exp_rms)) < 1);

base_end = g.n_baseline * g.chunk_samps;
check('baseline chunks are silent', ~any(N(1:base_end, :), 'all'));

quiet = false(g.n_samples, 1);
for c = 1:g.n_chunks
    quiet(info.chunk_start(c) + (0 : g.pad_samps + g.click_win_samps - 1)) = true;
end
check('silent through every pad and click window', ~any(N(quiet, :), 'all'));

% The original masks one sample past the window: burst_start is zero, the next is not.
zero_ok = true;  nz_ok = true;
for c = g.n_baseline + 1 : g.n_chunks
    zero_ok = zero_ok && all(N(info.burst_start(c), :) == 0);
    nz_ok   = nz_ok   && all(N(info.burst_start(c) + 1, :) ~= 0);
end
check('one extra masked sample after the window, as in the original', zero_ok && nz_ok);

bursts_on = true;
for c = g.n_baseline + 1 : g.n_chunks
    seg = N(info.burst_start(c) + (1 : g.burst_samps - 1), 1);
    bursts_on = bursts_on && nnz(seg) > 0.99 * numel(seg);
end
check('every sweep burst is present', bursts_on);

% New noise each trial, including the thrown-away one
bseg  = @(k) N(info.burst_start(top_chunk) + (1 : g.burst_samps - 1), k);
rmax = 0;
for a = 1:n_cols - 1
    for b = a + 1:n_cols
        r = corrcoef(bseg(a), bseg(b));
        rmax = max(rmax, abs(r(1, 2)));
    end
end
check('every pair of trials is uncorrelated (|r| < 0.1)', rmax < 0.1);

% Band and flatness of the loudest burst
x  = bseg(1);
P  = abs(fft(x)) .^ 2;
fq = (0:numel(x) - 1)' * fs / numel(x);
lo = params.elic_fc - params.elic_bandwidth_hz / 2;
hi = params.elic_fc + params.elic_bandwidth_hz / 2;
inband = fq >= lo & fq <= hi;
frac_in = sum(P(inband)) / sum(P(fq <= fs / 2));
fprintf('   %.1f%% of the burst energy is inside %.0f-%.0f Hz\n', 100 * frac_in, lo, hi);
check('burst energy is inside the band (> 95%)', frac_in > 0.95);

mid = (lo + hi) / 2;
lowhalf  = mean(P(fq >= lo  & fq <  mid));
highhalf = mean(P(fq >= mid & fq <= hi));
check('band is flat: halves within 1.5 dB', abs(10 * log10(lowhalf / highhalf)) < 1.5);

%% --- 4. The sweep ---

section('4. Sweep');
b  = info.chunk_rel_db;
sw = b(g.n_baseline + 1 : end);              % the 2K sweep chunks
K  = g.n_up_chunks;

check('chunk levels: NaN in baseline, finite in sweep', ...
    all(isnan(b(1:g.n_baseline))) && all(isfinite(sw)));
check('rising over the first K chunks',  all(diff(sw(1:K)) > 0));
check('falling over the last K chunks',  all(diff(sw(K + 1:end)) < 0));
check('falling half mirrors the rising half exactly', max(abs(sw - fliplr(sw))) < 1e-9);

span     = max(sw) - min(sw);
expected = (K - 1) * g.chunk_samps * params.level_range_db / (g.half_samps - 1);
fprintf('   level span over the chunks: %.2f dB (range asked: %g dB)\n', span, params.level_range_db);
check('span is the range less one chunk of ramp', abs(span - expected) < 0.01);
check('top chunk sits half a chunk below the top', ...
    abs(max(sw) + 0.5 * g.chunk_samps * params.level_range_db / g.half_samps) < 0.01);

% The noise follows the level plan. The original assigns each click the
% mean level over the WHOLE chunk, while the burst itself sits at the end
% of the chunk, so the actual burst level differs from it by up to
% (pad + window)/2 samples of ramp. Print that, and check the burst
% against the ramp at the burst.
meas = nan(1, numel(sw));   plan_burst = nan(1, numel(sw));
for j = 1:numel(sw)
    c   = g.n_baseline + j;
    s   = N(info.burst_start(c) + (1 : g.burst_samps - 1), 1);
    meas(j) = 20 * log10(sqrt(mean(s .^ 2)));
    idx = (j - 1) * g.chunk_samps + g.pad_samps + g.click_win_samps + 1 + (1 : g.burst_samps - 1);
    plan_burst(j) = mean(info.h_db(idx));
end
fprintf('   burst vs chunk level (original assigns the chunk level): max difference %.2f dB\n', ...
    max(abs(plan_burst - sw)));
fprintf('   measured vs planned burst level: max difference %.2f dB\n', ...
    max(abs((meas - max(meas)) - (plan_burst - max(plan_burst)))));
check('measured burst rms follows the ramp at the burst (< 1 dB)', ...
    max(abs((meas - max(meas)) - (plan_burst - max(plan_burst)))) < 1);
check('chunk level and burst level agree to within the burst offset (< 0.4 dB)', ...
    max(abs(plan_burst - sw)) < 0.4);

%% --- 5. Which burst is paired with which click ---

section('5. Click / burst bookkeeping');
p = info.click_prev_rel_db;

check('first n_baseline+1 clicks are baseline', ...
    all(info.click_is_baseline(1 : g.n_baseline + 1)) && ...
    ~any(info.click_is_baseline(g.n_baseline + 2 : end)));
check('2K-1 clicks have an elicitor before them', nnz(~info.click_is_baseline) == 2 * K - 1);
check('click c is paired with the level of chunk c-1', ...
    isequaln(p(2:end), b(1:end-1)) && isnan(p(1)));

% In the signal: the noise just before click c really has the level paired with it
ok = true;
for c = g.n_baseline + 2 : g.n_chunks
    before = N(info.burst_start(c - 1) + (1 : g.burst_samps - 1), 1);
    lvl    = 20 * log10(sqrt(mean(before .^ 2)));
    ok = ok && abs((lvl - max(meas)) - (p(c) - max(sw))) < 1.5;   % burst offset + noise
end
check('noise ahead of each click matches click_prev_rel_db (< 1.5 dB)', ok);

up_idx   = find(info.click_is_up);
down_idx = find(~info.click_is_up & ~info.click_is_baseline);
check('rising half has K clicks, falling half K-1', numel(up_idx) == K && numel(down_idx) == K - 1);
check('rising clicks are paired with rising levels',  all(diff(p(up_idx)) > 0));
check('falling clicks are paired with falling levels', all(diff(p(down_idx)) < 0));

%% --- 6. cal_apply_stimulus accepts both (atten mode) ---

section('6. cal_apply_stimulus, atten mode');

ws = warning('off', 'cal_apply_stimulus:notNormalized');
restore_warning = onCleanup(@() warning(ws));

pc = params;  pc.cal_type = 'atten';  pc.levels_dbspl = 20;  pc.apply_ear_cal = false;
[y1, c1] = cal_apply_stimulus(stim_out.ch1, pc);
check('click: attenuation 20 dB, as asked', isequal(c1.atten_db, 20));
check('click: no peak-normalization note', ~any(contains(c1.warnings, 'Stimulus peak')), strjoin(c1.warnings, ' | '));
check('click: waveform unchanged in atten mode', isequal(y1, stim_out.ch1(:)));

pe = params;  pe.cal_type = 'atten';  pe.levels_dbspl = 10;  pe.apply_ear_cal = false;
[y2, c2] = cal_apply_stimulus(stim_out.ch2(:, 1), pe);
check('elicitor: attenuation 10 dB, as asked (the original''s 4 + 6)', isequal(c2.atten_db, 10));
check('elicitor: noted as not peak-normalized (expected, as in the original)', ...
    any(contains(c2.warnings, 'Stimulus peak')));
check('elicitor: waveform unchanged in atten mode', isequal(y2, stim_out.ch2(:, 1)));

%% --- 7. File tag ---

section('7. File tag');
tag = memr_make_file_tag(params);
fprintf('   %s\n', tag);
check('file tag', strcmp(tag, 'swept_click20att_elic95FPL'));

%% --- Summary ---

fprintf('\n%d passed, %d failed.\n', n_pass, n_fail);
if n_fail > 0
    error('test_memr_stimulus:failed', '%d check(s) failed.', n_fail);
end

    function section(name)
        fprintf('\n%s\n', name);
    end

    function check(name, cond, detail)
        if nargin < 3, detail = ''; end
        if cond
            n_pass = n_pass + 1;
            fprintf('  PASS  %s\n', name);
        else
            n_fail = n_fail + 1;
            fprintf('  FAIL  %s\n', name);
            if ~isempty(detail), fprintf('        %s\n', detail); end
        end
    end

end

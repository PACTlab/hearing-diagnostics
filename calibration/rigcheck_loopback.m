function res = rigcheck_loopback(tdt, opts)
% RIGCHECK_LOOPBACK  Tier 1 steps 2 + 3: electrical loopback checks.
%   (a) AD/DA loop delay in samples, polarity, run-to-run jitter
%   (b) Attenuator accuracy: coarse sweep + 0.1 dB steps
%   (c) Loopback gain (recorded amplitude vs digital amplitude) - an
%       indirect check of step 1 if the ADC reads in volts
%
%   res = rigcheck_loopback(tdt)            % hardware
%   res = rigcheck_loopback([], struct('stub', true))   % synthetic test
%
% SETUP: BNC cable from RZ6 Out-A directly to the RZ6 input that the
% circuit records as 'dataout' (where the probe mic box normally goes).
% Driver and mic box DISCONNECTED. The script prompts you to move the
% cable to Out-B for the second channel.
%
% opts (all optional):
%   .stub          synthetic data, no hardware           (default false)
%   .stub_delay    injected delay for stub, samples      (default 65)
%   .channels      {'A','B'} or subset                   (default both)
%   .ref_peak      digital peak                          (default 0.95)
%   .atten_start   lowest attenuation used, dB           (default 20)
%                  Keep >= 20 unless you have confirmed the ADC input
%                  range can take ~4.75 V peak.
%   .coarse_db     coarse sweep levels                   (default atten_start:10:110)
%   .fine_db       fine sweep levels                     (default 30:0.1:31)
%   .tone_hz       sweep tone frequency                  (default 1000)
%   .tone_s        tone buffer length, s                 (default 0.25)
%   .n_avg         coherent averages per level           (default 8)
%   .n_delay_reps  delay measurement repeats             (default 10)
%
% Output res(k) per channel:
%   .delay_samps   delay of each repeat (integer peak)
%   .delay_frac    sub-sample estimate (parabolic)
%   .polarity      +1 / -1
%   .gain_db       loopback gain re digital amplitude (expect ~+14 dB if
%                  x5 DAC scaling and ADC in volts with no input scaling)
%   .atten_req / .atten_meas / .atten_err / .snr_db

if nargin < 2, opts = struct(); end
stub        = getOpt(opts, 'stub', false);
chans       = getOpt(opts, 'channels', {'A','B'});
ref_peak    = getOpt(opts, 'ref_peak', 0.95);
atten_start = getOpt(opts, 'atten_start', 20);
coarse_db   = getOpt(opts, 'coarse_db', atten_start:10:110);
fine_db     = getOpt(opts, 'fine_db', 30:0.1:31);
tone_hz     = getOpt(opts, 'tone_hz', 1000);
tone_s      = getOpt(opts, 'tone_s', 0.25);
n_avg       = getOpt(opts, 'n_avg', 8);
n_dreps     = getOpt(opts, 'n_delay_reps', 10);

ATT_MAX = 120;

if stub
    S.on    = true;
    S.delay = getOpt(opts, 'stub_delay', 65);
    S.gain  = 5;          % x5 DAC, ADC in volts
    S.noise = 2e-5;       % V RMS
    if isempty(tdt), tdt = struct('fs', 48828.125); end
    fprintf('\n*** STUB MODE: injected delay %d samples ***\n', S.delay);
else
    S.on = false;
end
fs = tdt.fs;

res = struct([]);

for k = 1:numel(chans)
    ch = chans{k};
    S.chan = ch;

    if ~stub
        r = input(sprintf(['\nConnect RZ6 Out-%s -> recorded ADC input ' ...
            '(driver + mic box disconnected). Enter to run, q to skip: '], ch), 's');
        if strcmpi(strtrim(r), 'q'), continue, end
    end
    fprintf('\n=== Output %s ===\n', ch);

    %% --- (a) Delay: single-sample impulse ---
    n_d  = 2^nextpow2(round(0.05 * fs));     % ~50 ms record
    i0   = 200;                              % impulse position (1-based)
    imp  = zeros(n_d, 1);
    imp(i0) = ref_peak;

    dly = zeros(n_dreps, 1); dfr = zeros(n_dreps, 1); pol = zeros(n_dreps, 1);
    for r = 1:n_dreps
        v = playrec(tdt, imp, ch, atten_start, S);
        [~, ip] = max(abs(v));
        dly(r) = ip - i0;
        pol(r) = sign(v(ip));
        if ip > 1 && ip < n_d
            y = abs(v(ip-1:ip+1));
            den = y(1) - 2*y(2) + y(3);
            frac = 0;
            if den ~= 0, frac = 0.5 * (y(1) - y(3)) / den; end
            dfr(r) = dly(r) + frac;
        else
            dfr(r) = dly(r);
        end
    end

    fprintf('Delay: %s samples (sub-sample mean %.2f, = %.3f ms)\n', ...
        mat2str(unique(dly)'), mean(dfr), mean(dfr) / fs * 1000);
    if numel(unique(dly)) > 1
        warning('rigcheck_loopback:jitter', ...
            ['Delay varied across repeats - this is a trigger/buffer ' ...
             'problem, not converter delay. Investigate before using.']);
    end
    if any(pol < 0)
        fprintf('Polarity: INVERTED (%d of %d repeats)\n', sum(pol < 0), n_dreps);
    else
        fprintf('Polarity: non-inverted\n');
    end

    %% --- (b) Attenuator sweep ---
    n_t = round(tone_s * fs);
    t   = (0:n_t-1)' / fs;
    nr  = round(0.005 * fs);
    ramp = sin(linspace(0, pi/2, nr)').^2;
    tone = ref_peak * sin(2*pi*tone_hz*t);
    tone(1:nr) = tone(1:nr) .* ramp;
    tone(end-nr+1:end) = tone(end-nr+1:end) .* flipud(ramp);

    % Steady-state analysis window (skip ramps + 10%)
    j0 = nr + round(0.1*n_t) + 1;
    j1 = n_t - nr - round(0.1*n_t);
    w  = 0.5 - 0.5*cos(2*pi*(0:(j1-j0))'/(j1-j0));
    e  = exp(-1i*2*pi*tone_hz*t(j0:j1));
    amp_of = @(x) 2 * abs(sum(x(j0:j1) .* w .* e)) / sum(w);

    % Noise floor: zero buffer, max attenuation
    vn = zeros(n_t, 1);
    for a = 1:n_avg
        vn = vn + playrec(tdt, zeros(n_t,1), ch, ATT_MAX, S);
    end
    noise_amp = amp_of(vn / n_avg);

    levels = [coarse_db(:); fine_db(:)];
    amp = zeros(numel(levels), 1);
    for L = 1:numel(levels)
        va = zeros(n_t, 1);
        for a = 1:n_avg
            va = va + playrec(tdt, tone, ch, levels(L), S);
        end
        amp(L) = amp_of(va / n_avg);
        drawnow limitrate
    end

    ref_amp  = amp(1);
    meas_db  = -20*log10(amp / ref_amp) + levels(1);   % measured atten
    err_db   = meas_db - levels;
    snr_db   = 20*log10(amp / noise_amp);
    gain_db  = 20*log10(ref_amp / (ref_peak * 10^(-levels(1)/20)));

    fprintf('Loopback gain: %+.2f dB re digital (expect ~+14 dB if x5 and ADC in volts)\n', gain_db);
    fprintf('Noise floor at %g Hz bin: %.2e (recorded units)\n\n', tone_hz, noise_amp);
    fprintf('  Requested   Measured    Error    SNR\n');
    for L = 1:numel(levels)
        flag = '';
        if snr_db(L) < 20, flag = '  <- low SNR, unreliable'; end
        if L == numel(coarse_db) + 1, fprintf('  --- fine steps ---\n'); end
        fprintf('  %7.1f    %7.2f   %+6.2f   %5.1f%s\n', ...
            levels(L), meas_db(L), err_db(L), snr_db(L), flag);
    end

    ok = snr_db >= 20;
    fprintf('\nMax |error| where SNR >= 20 dB: %.2f dB\n', max(abs(err_db(ok))));

    %% --- Store ---
    res(k).channel     = ch;
    res(k).fs          = fs;
    res(k).delay_samps = dly;
    res(k).delay_frac  = dfr;
    res(k).polarity    = mode(pol);
    res(k).gain_db     = gain_db;
    res(k).atten_req   = levels;
    res(k).atten_meas  = meas_db;
    res(k).atten_err   = err_db;
    res(k).snr_db      = snr_db;
    res(k).noise_amp   = noise_amp;
    res(k).stub        = stub;
    res(k).when        = datestr(now, 'yyyy-mm-dd HH:MM:SS');

    %% --- Plot ---
    figure('Name', sprintf('Loopback Out-%s', ch));
    subplot(2,1,1);
    plot(levels(ok), err_db(ok), 'o-'); hold on
    plot(levels(~ok), err_db(~ok), 'x', 'Color', [0.6 0.6 0.6]);
    yline(0, ':'); grid on
    xlabel('Requested attenuation (dB)'); ylabel('Error (dB)');
    title(sprintf('Out-%s attenuator error (x = SNR < 20 dB)', ch));
    subplot(2,1,2);
    stem(dly, 'filled'); grid on
    xlabel('Repeat'); ylabel('Delay (samples)');
    title(sprintf('Loop delay: %.2f samples (%.3f ms)', mean(dfr), mean(dfr)/fs*1000));
end

% Leave the rig quiet
if ~stub
    setTag(tdt, 'attA', ATT_MAX);
    setTag(tdt, 'attB', ATT_MAX);
end

if ~isempty(res)
    fprintf('\nCompare to config tdt.ADdelay = 248 (placeholder). ');
    fprintf('Do NOT edit config until both channels agree and repeat.\n');
end
end

%% ================================================================
function v = playrec(tdt, buf, ch, att, S)
% Play buf on channel ch at attenuation att (other channel silent, max
% attenuation) and return the recorded 'dataout' buffer.
ATT_MAX = 120;
n = numel(buf);

if S.on
    if ch ~= S.chan, v = S.noise*randn(n,1); return, end
    s = S.gain * 10^(-att/20) * buf;
    v = [zeros(S.delay,1); s(1:end-S.delay)] + S.noise*randn(n,1);
    return
end

z = zeros(n, 1);
if ch == 'A'
    bufL = buf; bufR = z; attA = att; attB = ATT_MAX;
else
    bufL = z; bufR = buf; attA = ATT_MAX; attB = att;
end

ok1 = invoke(tdt.RZ, 'WriteTagVEX', 'datainL', 0, 'F32', bufL');
ok2 = invoke(tdt.RZ, 'WriteTagVEX', 'datainR', 0, 'F32', bufR');
if ~ok1 || ~ok2
    error('rigcheck_loopback:bufferWriteFailed', ...
        'WriteTagVEX failed for %d samples (circuit buffer too small?).', n);
end
setTag(tdt, 'attA', attA);
setTag(tdt, 'attB', attB);
setTag(tdt, 'nsamps', n);

invoke(tdt.RZ, 'SoftTrg', 1);
t0 = tic;
timeout_s = max(1, 5 * n / tdt.fs);
while invoke(tdt.RZ, 'GetTagVal', 'indexin') < n
    if toc(t0) > timeout_s
        invoke(tdt.RZ, 'SoftTrg', 8);
        error('rigcheck_loopback:timeout', 'Acquisition stalled.');
    end
    drawnow limitrate
end
v = invoke(tdt.RZ, 'ReadTagVEX', 'dataout', 0, n, 'F32', 'F64', 1);
v = v(:);
invoke(tdt.RZ, 'SoftTrg', 8);
end

function setTag(tdt, name, val)
% SetTagVal fails silently on a wrong tag name - check it.
if ~invoke(tdt.RZ, 'SetTagVal', name, val)
    error('rigcheck_loopback:setTagFailed', ...
        'SetTagVal(''%s'') failed - tag name not in the loaded circuit?', name);
end
end

function v = getOpt(opts, name, default)
if isfield(opts, name) && ~isempty(opts.(name))
    v = opts.(name);
else
    v = default;
end
end

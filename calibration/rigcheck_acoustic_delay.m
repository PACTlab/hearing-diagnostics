function res = rigcheck_acoustic_delay(tdt, opts)
% RIGCHECK_ACOUSTIC_DELAY  Tier 1 step 7: driver-to-probe-tip acoustic delay.
%
% Plays a short click on each driver, records it on the probe mic in a
% coupler, removes the electrical loop delay (ADdelay), and reports:
%   onset_ms  - first arrival (threshold crossing)   <- use this one
%   peak_ms   - time of the largest peak
%   phase_ms  - linear phase-slope fit over a band (includes driver/
%               coupler resonance group delay, so it reads LONGER than
%               onset - reported for comparison only)
%
%   res = rigcheck_acoustic_delay(tdt)
%   res = rigcheck_acoustic_delay([], struct('stub', true))
%
% SETUP: probe sealed in the coupler. Driver 1 on Out-A, driver 2 on
% Out-B. Probe mic box -> the RZ6 input recorded as 'dataout'. Box gain
% at 1x to start.
%
% The measured delay includes the mic + preamp electronics (normally a
% few tens of microseconds at most).
%
% opts (all optional):
%   .stub        synthetic data                        (default false)
%   .stub_delay_ms  injected acoustic delay [d1 d2]    (default [0.60 0.75])
%   .ad_delay    electrical loop delay, samples        (default tdt.ADdelay)
%   .drivers     [1 2] or subset                       (default [1 2])
%   .atten_db    click attenuation                     (default 40)
%   .ref_peak    click amplitude                       (default 0.95)
%   .click_us    click duration                        (default 50)
%   .n_avg       clicks averaged (alternating polarity, even) (default 64)
%   .pre_ms      baseline before click                 (default 2)
%   .rec_ms      record length after click             (default 18)
%   .thresh_sd   onset threshold, x baseline SD        (default 5)
%   .thresh_frac onset threshold, x peak               (default 0.10)
%   .band_hz     phase-slope fit band                  (default [500 6000])

if nargin < 2, opts = struct(); end
stub      = getOpt(opts, 'stub', false);
drivers   = getOpt(opts, 'drivers', [1 2]);
atten_db  = getOpt(opts, 'atten_db', 20);
ref_peak  = getOpt(opts, 'ref_peak', 0.95);
click_us  = getOpt(opts, 'click_us', 50);
n_avg     = getOpt(opts, 'n_avg', 128);
pre_ms    = getOpt(opts, 'pre_ms', 2);
rec_ms    = getOpt(opts, 'rec_ms', 18);
k_sd      = getOpt(opts, 'thresh_sd', 5);
k_frac    = getOpt(opts, 'thresh_frac', 0.10);
band_hz   = getOpt(opts, 'band_hz', [500 6000]);

ATT_MAX = 120;
if mod(n_avg, 2), n_avg = n_avg + 1; end

if stub
    if isempty(tdt), tdt = struct('fs', 50000, 'ADdelay', 98); end
    S.on = true;
    S.delay_ms = getOpt(opts, 'stub_delay_ms', [0.60 0.75]);
    fprintf('\n*** STUB MODE: injected acoustic delay %s ms ***\n', mat2str(S.delay_ms));
else
    S.on = false;
end
fs = tdt.fs;

% --- Electrical loop delay ---
if isfield(opts, 'ad_delay') && ~isempty(opts.ad_delay)
    ad = opts.ad_delay;
elseif isfield(tdt, 'ADdelay')
    ad = tdt.ADdelay;
else
    error('rigcheck_acoustic_delay:noADdelay', ...
        'No ADdelay: pass opts.ad_delay (measured: 98 samples at this fs).');
end
if ad == 248
    warning('rigcheck_acoustic_delay:placeholder', ...
        ['tdt.ADdelay is still the 248 placeholder. Measured value was 98 - ' ...
         'pass struct(''ad_delay'', 98) or update config first.']);
end
fprintf('Using ADdelay = %d samples at fs = %g Hz\n', ad, fs);

% --- Click ---
i0  = round(pre_ms/1000 * fs) + 1;              % click start (1-based)
n   = i0 - 1 + round(rec_ms/1000 * fs);
nc  = max(1, round(click_us*1e-6 * fs));
clk = zeros(n, 1);
clk(i0:i0+nc-1) = ref_peak;

res = struct([]);

for k = 1:numel(drivers)
    d  = drivers(k);
    ch = 'A'; if d == 2, ch = 'B'; end
    S.drv = d;

    if ~stub
        r = input(sprintf(['\nDriver %d (Out-%s): probe sealed in coupler? ' ...
            'Enter to run, q to skip: '], d, ch), 's');
        if strcmpi(strtrim(r), 'q'), continue, end
    end
    fprintf('\n=== Driver %d (Out-%s) ===\n', d, ch);

    % --- Alternating-polarity average ---
    acc = zeros(n, 1);
    vmax = 0;
    for a = 1:n_avg
        p = 1 - 2*mod(a+1, 2);                   % +1, -1, +1, ...
        v = playrec(tdt, p*clk, ch, atten_db, ad, S, fs, i0);
        vmax = max(vmax, max(abs(v)));
        acc = acc + p * v;
        drawnow limitrate
    end
    y = acc / n_avg;

    if vmax > 5
        warning('rigcheck_acoustic_delay:level', ...
            ['Raw peak %.2f V - near ADC/preamp limits. Increase atten_db ' ...
             'or lower box gain.'], vmax);
    end

    % --- Onset ---
    base  = y(1:i0-1);
    sd    = std(base);
    post  = y(i0:end);
    [pk, ipk] = max(abs(post));
    thr   = max(k_sd * sd, k_frac * pk);
    ion   = find(abs(post) > thr, 1, 'first');
    snr   = 20*log10(pk / max(sd, eps));

    onset_ms = (ion - 1) / fs * 1000;
    peak_ms  = (ipk - 1) / fs * 1000;

    % --- Phase-slope delay over band ---
    nfft = 2^nextpow2(8 * numel(post));
    H    = fft(post, nfft) ./ fft(clk(i0:end), nfft);
    f    = (0:nfft-1)' * fs / nfft;
    ib   = f >= band_hz(1) & f <= band_hz(2);
    ph   = unwrap(angle(H(ib)));
    c    = polyfit(2*pi*f(ib), ph, 1);
    phase_ms = -c(1) * 1000;

    fprintf('Onset: %.3f ms (%d samples)   Peak: %.3f ms   Phase-slope (%g-%g Hz): %.3f ms\n', ...
        onset_ms, ion-1, peak_ms, band_hz(1), band_hz(2), phase_ms);
    fprintf('Peak SNR re baseline: %.1f dB   (threshold %.2e)\n', snr, thr);
    if snr < 30
        warning('rigcheck_acoustic_delay:lowSNR', ...
            'SNR < 30 dB - onset may be late. Lower atten_db or raise n_avg.');
    end
    if onset_ms < 0.02
        warning('rigcheck_acoustic_delay:tooEarly', ...
            ['Onset at ~0 ms - check ADdelay value, or an electrical ' ...
             'artifact in the mic channel.']);
    end

    res(k).driver   = d;
    res(k).channel  = ch;
    res(k).onset_ms = onset_ms;
    res(k).peak_ms  = peak_ms;
    res(k).phase_ms = phase_ms;
    res(k).snr_db   = snr;
    res(k).wave     = y;
    res(k).t_ms     = ((1:n)' - i0) / fs * 1000;
    res(k).fs       = fs;
    res(k).ad_delay = ad;
    res(k).stub     = stub;
    res(k).when     = datestr(now, 'yyyy-mm-dd HH:MM:SS');
end

if ~stub
    setTag(tdt, 'attA', ATT_MAX);
    setTag(tdt, 'attB', ATT_MAX);
end

if isempty(res), return, end

% --- Plot ---
figure('Name', 'Acoustic delay (coupler click)');
cols = lines(numel(res));
for k = 1:numel(res)
    subplot(numel(res), 1, k);
    plot(res(k).t_ms, res(k).wave, 'Color', cols(k,:)); hold on
    xline(0, ':', 'click');
    xline(res(k).onset_ms, '--', sprintf('onset %.3f ms', res(k).onset_ms));
    xlim([-1, max(3, 4*res(k).peak_ms)]); grid on
    xlabel('Time re electrical click (ms)'); ylabel('Mic (V)');
    title(sprintf('Driver %d (Out-%s)', res(k).driver, res(k).channel));
end

fprintf('\nSuggested probe-profile entry (not written to config):\n');
fprintf('  acoustic_delay_ms = %s;   %% driver 1, 2 - onset, coupler, %s\n', ...
    mat2str(round([res.onset_ms]*1000)/1000), datestr(now, 'yyyy-mm-dd'));
if stub
    fprintf('Stub check: injected %s ms\n', mat2str(S.delay_ms(drivers)));
end
end

%% ================================================================
function v = playrec(tdt, buf, ch, att, ad, S, fs, i0)
% Play buf on one channel, return recording with ADdelay removed.
ATT_MAX = 120;
n = numel(buf);

if S.on
    % Synthetic probe response: short band-limited arrival + damped
    % resonance (3 kHz), delayed by the injected acoustic delay.
    dly = round(S.delay_ms(S.drv)/1000 * fs);
    t   = (0:round(0.01*fs))' / fs;
    h   = zeros(numel(t), 1);
    h(1:3) = [0.5 1 0.5];
    h   = h + 0.8 * exp(-t/0.0008) .* sin(2*pi*3000*t);
    h   = 0.05 * h;                                % V per unit drive
    s   = conv(buf * 10^(-att/20) * 100, h);
    s   = s(1:n);
    v   = [zeros(dly,1); s(1:end-dly)] + 2e-5*randn(n,1);
    return
end

np = n + ad;                                       % pad for loop delay
z  = zeros(np, 1);
b  = z; b(1:n) = buf;
if ch == 'A'
    bufL = b; bufR = z; attA = att; attB = ATT_MAX;
else
    bufL = z; bufR = b; attA = ATT_MAX; attB = att;
end

ok1 = invoke(tdt.RZ, 'WriteTagVEX', 'datainL', 0, 'F32', bufL');
ok2 = invoke(tdt.RZ, 'WriteTagVEX', 'datainR', 0, 'F32', bufR');
if ~ok1 || ~ok2
    error('rigcheck_acoustic_delay:bufferWriteFailed', ...
        'WriteTagVEX failed for %d samples.', np);
end
setTag(tdt, 'attA', attA);
setTag(tdt, 'attB', attB);
setTag(tdt, 'nsamps', np);

invoke(tdt.RZ, 'SoftTrg', 1);
t0 = tic;
timeout_s = max(1, 5 * np / fs);
while invoke(tdt.RZ, 'GetTagVal', 'indexin') < np
    if toc(t0) > timeout_s
        invoke(tdt.RZ, 'SoftTrg', 8);
        error('rigcheck_acoustic_delay:timeout', 'Acquisition stalled.');
    end
    drawnow limitrate
end
raw = invoke(tdt.RZ, 'ReadTagVEX', 'dataout', 0, np, 'F32', 'F64', 1);
invoke(tdt.RZ, 'SoftTrg', 8);
raw = raw(:);
v = raw(ad+1:end);                                 % remove loop delay
end

function setTag(tdt, name, val)
if ~invoke(tdt.RZ, 'SetTagVal', name, val)
    error('rigcheck_acoustic_delay:setTagFailed', ...
        'SetTagVal(''%s'') failed - tag not in the loaded circuit?', name);
end
end

function v = getOpt(opts, name, default)
if isfield(opts, name) && ~isempty(opts.(name))
    v = opts.(name);
else
    v = default;
end
end
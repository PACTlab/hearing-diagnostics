function out = rigcheck_tone_peak(tdt, opts)
% RIGCHECK_TONE_PEAK  Tier 1 step 1: play a 1 kHz tone at ref_peak and 0 dB
% attenuation, first on output A, then on output B, for scope/meter checks.
%
%   out = rigcheck_tone_peak(tdt)
%   out = rigcheck_tone_peak(tdt, opts)
%
% tdt : the struct from your usual init (needs tdt.RZ and tdt.fs), with
%       the play/record circuit already loaded and running.
%
% opts (all optional):
%   .freq_hz     tone frequency                 (default 1000)
%   .ref_peak    digital peak amplitude         (default 0.95)
%   .burst_s     length of each burst           (default 1.0)
%   .n_bursts    bursts per channel             (default 10)
%   .ramp_ms     cos^2 on/off ramp              (default 5)
%   .atten_db    attenuation on active channel  (default 0)
%   .confirm     ask before playing             (default true)
%
% Expected at the output (TDT buffers in volts, x5 in RPvds):
%   ref_peak * 5 = 4.75 V peak  (~3.36 V RMS for a sine)
%
% SAFETY: 0 dB attenuation at full scale is very loud. Probe unplugged,
% or driver in a coupler. NEVER in an ear.
%
% Notes:
%   - Bursts have small gaps between them (trigger/readback overhead).
%     Read peak on a scope during a burst. A true-RMS meter may read low
%     if it averages across gaps - use a longer burst_s if the circuit
%     buffer allows.
%   - If an output is looped back to the recorded ADC input, the script
%     also reports the recorded peak/RMS (in the circuit's input units).
%   - The inactive channel is held at 120 dB attenuation with a zero buffer.

if nargin < 2, opts = struct(); end
freq_hz  = getOpt(opts, 'freq_hz',  1000);
ref_peak = getOpt(opts, 'ref_peak', 0.95);
burst_s  = getOpt(opts, 'burst_s',  1.0);
n_bursts = getOpt(opts, 'n_bursts', 10);
ramp_ms  = getOpt(opts, 'ramp_ms',  5);
atten_db = getOpt(opts, 'atten_db', 0);
confirm  = getOpt(opts, 'confirm',  true);

ATT_MAX = 120;
fs = tdt.fs;

%% --- Build tone burst ---
n  = round(burst_s * fs);
t  = (0:n-1)' / fs;
y  = ref_peak * sin(2*pi*freq_hz*t);

nr = round(ramp_ms/1000 * fs);
if nr > 0
    r = sin(linspace(0, pi/2, nr)').^2;
    y(1:nr)         = y(1:nr) .* r;
    y(end-nr+1:end) = y(end-nr+1:end) .* flipud(r);
end
z = zeros(n, 1);

fprintf('\nrigcheck_tone_peak: %.0f Hz, digital peak %.3f, atten %.1f dB\n', ...
    freq_hz, ref_peak, atten_db);
fprintf('Expected output: %.3f V peak / %.3f V RMS (if x5 scaling)\n\n', ...
    ref_peak*5, ref_peak*5/sqrt(2));

chans = {'A', 'B'};
out = struct('channel', chans, 'rec_peak', NaN, 'rec_rms', NaN);

for c = 1:2
    if confirm
        reply = input(sprintf(['About to play on OUTPUT %s at %.1f dB atten. ' ...
            'Probe out of ear? [y/N]: '], chans{c}, atten_db), 's');
        if ~strcmpi(strtrim(reply), 'y')
            fprintf('Skipped output %s.\n', chans{c});
            continue
        end
    end

    if c == 1
        bufL = y; bufR = z; attA = atten_db; attB = ATT_MAX;
    else
        bufL = z; bufR = y; attA = ATT_MAX; attB = atten_db;
    end

    ok1 = invoke(tdt.RZ, 'WriteTagVEX', 'datainL', 0, 'F32', bufL');
    ok2 = invoke(tdt.RZ, 'WriteTagVEX', 'datainR', 0, 'F32', bufR');
    if ~ok1 || ~ok2
        error('rigcheck_tone_peak:bufferWriteFailed', ...
            ['WriteTagVEX failed for %d samples - circuit buffer may be ' ...
             'too small. Try a shorter opts.burst_s.'], n);
    end
    invoke(tdt.RZ, 'SetTagVal', 'attA', attA);
    invoke(tdt.RZ, 'SetTagVal', 'attB', attB);
    invoke(tdt.RZ, 'SetTagVal', 'nsamps', n);

    fprintf('Playing output %s: %d x %.2f s bursts ...\n', chans{c}, n_bursts, burst_s);
    pk = zeros(n_bursts, 1); rm = zeros(n_bursts, 1);
    timeout_s = max(1, 5 * burst_s);

    for b = 1:n_bursts
        invoke(tdt.RZ, 'SoftTrg', 1);
        t0 = tic;
        while invoke(tdt.RZ, 'GetTagVal', 'indexin') < n
            if toc(t0) > timeout_s
                invoke(tdt.RZ, 'SoftTrg', 8);
                error('rigcheck_tone_peak:timeout', ...
                    'Acquisition stalled on output %s, burst %d.', chans{c}, b);
            end
            drawnow limitrate
        end
        v = invoke(tdt.RZ, 'ReadTagVEX', 'dataout', 0, n, 'F32', 'F64', 1);
        invoke(tdt.RZ, 'SoftTrg', 8);

        % Steady-state portion only (skip ramps + 10%)
        i0 = nr + round(0.1*n) + 1;
        i1 = n - nr - round(0.1*n);
        seg = v(i0:i1);
        pk(b) = max(abs(seg));
        rm(b) = sqrt(mean(seg.^2));
    end

    out(c).rec_peak = median(pk);
    out(c).rec_rms  = median(rm);
    fprintf('  Recorded ADC (if looped back): peak %.4f, RMS %.4f\n\n', ...
        out(c).rec_peak, out(c).rec_rms);
end

% Leave the rig quiet
invoke(tdt.RZ, 'SetTagVal', 'attA', ATT_MAX);
invoke(tdt.RZ, 'SetTagVal', 'attB', ATT_MAX);
fprintf('Done. Both outputs set to %d dB attenuation.\n', ATT_MAX);

end

function v = getOpt(opts, name, default)
if isfield(opts, name) && ~isempty(opts.(name))
    v = opts.(name);
else
    v = default;
end
end
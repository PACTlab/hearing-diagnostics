function earcal_gui(save_dir, metadata, on_close_callback)
% EARCAL_GUI  In-ear calibration GUI (click FPL/SPL).
%
% Runs the click ear cal for the chosen ear and driver(s) against the
% current probe calibration, designs the correction filter, and saves the
% result into the session. Both FPL and SPL are always computed; the
% FPL/SPL selector sets which one the correction filter flattens and which
% one the cal is marked as targeting.
%
% Needs a usable probe calibration (made today, same probe and delay
% setting). If there isn't one, the Start button stays disabled and the
% status line says why.
%
% The tone-sweep cross-check is a placeholder until it is built.
%
% Replaces ear_cal_gui. Same layout, new engine. Saved files are named
% <subject>_<date>_EARCAL_<R|L>_D<drivers>_run###.mat.

if nargin < 3; on_close_callback = []; end
if nargin < 2; metadata = []; end
if nargin < 1; save_dir = ''; end

%% --- Session ---

if isempty(save_dir) || isempty(metadata)
    [save_dir, metadata] = session_load_or_create();
    if isempty(save_dir); return; end
end

%% --- Config and hardware ---

cfg    = config_load();
tdt    = tdt_init(cfg, 'ear_cal');
params = earcal_default_params();
pp     = probecal_default_params();   % the delay setting the probe cal uses

%% --- State ---

state.stub      = isempty(tdt);
state.running   = false;
state.fit       = [];
state.pc_path   = '';
state.ec        = [];
state.ec_path   = '';
params.stub_mode = state.stub;

colors = [0.10 0.15 0.45; 0.55 0.05 0.10];

%% --- Figure ---

fig = uifigure( ...
    'Name',            sprintf('Ear Cal — %s', metadata.subject_id), ...
    'Position',        [100 100 980 780], ...
    'CloseRequestFcn', @(~,~) onClose());

mainGrid = uigridlayout(fig, [6 1]);
mainGrid.RowHeight  = {52, 62, 26, '1x', 84, 24};
mainGrid.Padding    = [10 10 10 10];
mainGrid.RowSpacing = 6;

%% --- Row 1: Subject bar ---

subjectPanel = uipanel(mainGrid, 'BorderType', 'line', 'BackgroundColor', 'w');
subjectPanel.Layout.Row = 1;

subGrid = uigridlayout(subjectPanel, [1 5]);
subGrid.ColumnWidth     = {80, 100, 100, 100, '1x'};
subGrid.Padding         = [10 6 10 6];
subGrid.ColumnSpacing   = 12;
subGrid.BackgroundColor = 'w';

makeInfoChip(subGrid, 'Subject',  metadata.subject_id, 1);
makeInfoChip(subGrid, 'Species',  metadata.species,    2);
makeInfoChip(subGrid, 'Operator', metadata.operator,   3);
makeInfoChip(subGrid, 'Date',     metadata.date,       4);

if state.stub
    stubLbl = uilabel(subGrid, ...
        'Text', '⚠ STUB MODE', 'FontSize', 11, 'FontWeight', 'bold', ...
        'HorizontalAlignment', 'center', ...
        'BackgroundColor', [0.85 0.20 0.10], 'FontColor', [1 1 1]);
    stubLbl.Layout.Row    = 1;
    stubLbl.Layout.Column = 5;
end

%% --- Row 2: Controls ---

ctrlPanel = uipanel(mainGrid, 'BorderType', 'line', 'BackgroundColor', 'w');
ctrlPanel.Layout.Row = 2;

ctrlGrid = uigridlayout(ctrlPanel, [2 7]);
ctrlGrid.RowHeight       = {14, 28};
ctrlGrid.ColumnWidth     = {'1x', '1.4x', '1x', '1.2x', 90, 100, 100};
ctrlGrid.Padding         = [8 4 8 4];
ctrlGrid.RowSpacing      = 2;
ctrlGrid.ColumnSpacing   = 8;
ctrlGrid.BackgroundColor = 'w';

labels = {'Ear (probe in)', 'Drivers', 'Target', 'Canal diameter (cm)'};
for k = 1:numel(labels)
    l = uilabel(ctrlGrid, 'Text', labels{k}, 'FontSize', 9, 'FontColor', [0.55 0.55 0.55]);
    l.Layout.Row = 1;  l.Layout.Column = k;
end

earDrop = uidropdown(ctrlGrid, 'Items', {'Right', 'Left'}, 'Value', params.ear);
earDrop.Layout.Row = 2;  earDrop.Layout.Column = 1;

driverDrop = uidropdown(ctrlGrid, 'Items', {'Both drivers', 'Driver 1', 'Driver 2'});
driverDrop.Layout.Row = 2;  driverDrop.Layout.Column = 2;

targetDrop = uidropdown(ctrlGrid, 'Items', {'FPL', 'SPL'}, 'Value', params.target);
targetDrop.Layout.Row = 2;  targetDrop.Layout.Column = 3;

canalEdit = uieditfield(ctrlGrid, 'text', 'Value', defaultCanal(params, metadata));
canalEdit.Layout.Row = 2;  canalEdit.Layout.Column = 4;

runBtn = uibutton(ctrlGrid, ...
    'Text', '▶  Start', 'FontWeight', 'bold', ...
    'BackgroundColor', [0.11 0.62 0.46], 'FontColor', [0.88 0.96 0.93], ...
    'ButtonPushedFcn', @(~,~) onRun());
runBtn.Layout.Row = 2;  runBtn.Layout.Column = 5;

toneBtn = uibutton(ctrlGrid, ...
    'Text', 'Tone sweep', 'Enable', 'off', ...
    'Tooltip', 'Cross-check against the click cal. Not built yet.');
toneBtn.Layout.Row = 2;  toneBtn.Layout.Column = 6;

loadBtn = uibutton(ctrlGrid, ...
    'Text', 'Load existing', ...
    'ButtonPushedFcn', @(~,~) onLoadExisting());
loadBtn.Layout.Row = 2;  loadBtn.Layout.Column = 7;

%% --- Row 3: Probe cal status ---

pcLbl = uilabel(mainGrid, 'Text', '', 'FontSize', 11);
pcLbl.Layout.Row = 3;

%% --- Row 4: Plots ---

plotPanel = uipanel(mainGrid, 'BorderType', 'line', 'BackgroundColor', 'w');
plotPanel.Layout.Row = 4;

plotGrid = uigridlayout(plotPanel, [2 2]);
plotGrid.Padding         = [4 4 4 4];
plotGrid.RowSpacing      = 6;
plotGrid.ColumnSpacing   = 6;
plotGrid.BackgroundColor = 'w';

axLevel = makeAx(plotGrid, 1, 1, 'Level at 0 dB attenuation', 'dB re 20 µPa');
axRefl  = makeAx(plotGrid, 1, 2, 'Absorbance', 'Absorbance (%)');
axFilt  = makeAx(plotGrid, 2, 1, 'Correction filter',         'Gain (dB)');
axPred  = makeAx(plotGrid, 2, 2, 'Predicted level after filter', 'dB re 20 µPa');

%% --- Row 5: Messages ---

msgBox = uitextarea(mainGrid, 'Editable', 'off', 'FontSize', 11, ...
    'Value', {'Place the probe in the ear, then press Start.'});
msgBox.Layout.Row = 5;

%% --- Row 6: Status ---

statusBar = uilabel(mainGrid, 'Text', 'Ready.', 'FontSize', 11, 'FontColor', [0.4 0.4 0.4]);
statusBar.Layout.Row = 6;

refreshProbeCal();
% The old script used the probe cal's cavity diameter for Z0.
if isempty(strtrim(canalEdit.Value)) && ~isempty(state.fit)
    canalEdit.Value = num2str(state.fit.conditions.cav_diam_cm);
end

%% ================================================================
%  CALLBACKS
%% ================================================================

    function onRun()
        if state.running; return; end

        d_cm = str2double(canalEdit.Value);
        if ~isfinite(d_cm) || d_cm <= 0
            uialert(fig, 'Enter the ear-canal diameter in cm.', 'Canal diameter');
            return
        end
        if d_cm > 2
            uialert(fig, ...
                sprintf('%.2f cm is too large for a canal. Is it in mm?', d_cm), ...
                'Canal diameter');
            return
        end

        refreshProbeCal();
        if isempty(state.fit)
            uialert(fig, pcLbl.Text, 'No usable probe calibration');
            return
        end

        p              = params;
        p.ear          = earDrop.Value;
        p.target       = targetDrop.Value;
        p.drivers      = driversFromDrop(driverDrop.Value);
        p.canal_diam_cm = d_cm;

        setBusy(true);
        cleanup = onCleanup(@() setBusy(false)); %#ok<NASGU>

        try
            setStatus('Playing clicks...');
            meas = earcal_measure_click(cfg, p, tdt, state.fit);

            setStatus('Computing FPL and SPL...');
            ec = earcal_compute(meas, state.fit, p, state.pc_path);

            setStatus('Designing correction filter...');
            ec = earcal_design_filters(ec, p);

            setStatus('Saving...');
            [fpath, metadata] = earcal_save(save_dir, metadata, p, meas, ec);
        catch e
            setStatus('Ear cal failed.');
            uialert(fig, e.message, 'Ear cal error');
            return
        end

        state.ec      = ec;
        state.ec_path = fpath;
        plotEc(ec);
        showMessages(ec, fpath);

        [~, name] = fileparts(fpath);
        if ec.ok
            setStatus(sprintf('Saved %s.', name));
        else
            setStatus(sprintf('Saved %s, but it did not pass its checks and will not be used.', name));
        end
    end

    function onLoadExisting()
        [f, pth] = uigetfile(fullfile(save_dir, '*_EARCAL_*_D*.mat'), ...
            'Select a click ear cal from this session');
        if isequal(f, 0); return; end
        fpath = fullfile(pth, f);

        try
            S = load(fpath, 'run');
            ec = S.run.result;
            if ~strcmpi(S.run.info.measure_type, 'EARCAL') || ...
                    ~isfield(ec, 'fpl_at_ref_db')
                error('This is not a click ear cal (tone-sweep files from the old GUI cannot be shown).');
            end
        catch e
            uialert(fig, e.message, 'Invalid file');
            return
        end

        state.ec      = ec;
        state.ec_path = fpath;
        plotEc(ec);
        showMessages(ec, fpath);
        setStatus(sprintf('Viewing %s. Measures use the newest usable cal automatically.', f));
    end

    function onClose()
        if state.running
            uialert(fig, 'A measurement is running. Wait for it to finish.', 'Cannot close');
            return
        end
        if ~isempty(tdt)
            tdt_close(tdt);
        end
        if ~isempty(on_close_callback)
            on_close_callback();
        end
        delete(fig);
    end

%% ================================================================
%  NESTED HELPERS
%% ================================================================

    function refreshProbeCal()
        state.fit     = [];
        state.pc_path = '';
        try
            current = probecal_current_conditions(cfg, tdt, pp.delay_comp);
            [cal, pth, info] = probecal_lookup(cfg, current, struct('allow_stub', state.stub));
        catch e
            setPcLabel(sprintf('Probe cal error: %s', e.message), false);
            return
        end

        if isempty(cal)
            setPcLabel(info.message, false);
            return
        end
        if ~isfield(cal, 'fit')
            setPcLabel(['Probe cal file has no ''fit'' field. Check getFit in ' ...
                        'earcal_gui against the saved cal struct.'], false);
            return
        end
        state.fit     = cal.fit;
        state.pc_path = pth;
        setPcLabel(info.message, true);
    end

    function setPcLabel(msg, ok)
        pcLbl.Text = msg;
        if ok
            pcLbl.FontColor = [0.10 0.45 0.25];
        else
            pcLbl.FontColor = [0.75 0.15 0.10];
        end
        if ~state.running
            runBtn.Enable = onOff(ok);
        end
    end

    function setBusy(tf)
        state.running = tf;
        if tf
            runBtn.Enable  = 'off';
            loadBtn.Enable = 'off';
        else
            runBtn.Enable  = onOff(~isempty(state.fit));
            loadBtn.Enable = 'on';
        end
        drawnow;
    end

    function setStatus(msg)
        statusBar.Text = msg;
        fprintf('%s\n', msg);
        drawnow limitrate;
    end

    function showMessages(ec, fpath)
        [~, name] = fileparts(fpath);
        lines = {sprintf('%s   target %s', name, ec.target)};
        for d = 1:numel(ec.drivers)
            F = ec.filter(min(d, numel(ec.filter)));
            lines{end+1} = sprintf( ...
                ['Driver %d: %s   SNR %.0f dB   LF admittance phase %.0f°   LF absorbance %.2f   filter %s ' ...
                 '(delay %d samp)'], ...
                ec.drivers(d), passStr(ec.pass(d)), ec.snr_db(d), ...
                -ec.leak_phase_deg(d), lfAbs(ec, d), passStr(F.ok), F.eq_delay_samples); %#ok<AGROW>
        end
        for k = 1:numel(ec.flags)
            lines{end+1} = ['⚠ ' ec.flags{k}]; %#ok<AGROW>
        end
        if isfield(ec, 'filter')
            for d = 1:numel(ec.filter)
                for k = 1:numel(ec.filter(d).flags)
                    lines{end+1} = sprintf('⚠ Filter, driver %d: %s', ...
                        ec.drivers(d), ec.filter(d).flags{k}); %#ok<AGROW>
                end
            end
        end
        for k = 1:numel(ec.notes)
            lines{end+1} = ['• ' ec.notes{k}]; %#ok<AGROW>
        end
        msgBox.Value = lines;
    end

    function plotEc(ec)
        cla(axLevel); cla(axRefl); cla(axFilt); cla(axPred);
        for a = [axLevel axRefl axFilt axPred]
            hold(a, 'on');
        end

        band = ec.conditions.band_hz / 1e3;
        f    = ec.freq / 1e3;
        fs   = ec.conditions.fs;
        has_filter = isfield(ec, 'filter');
        nfft = 2^14;
        ff   = (0:nfft/2-1)' * fs / nfft / 1e3;

        for d = 1:numel(ec.drivers)
            c  = colors(min(d, 2), :);
            in = ec.valid(:, d);
            w_fpl = 1 + 1.2 * strcmp(ec.target, 'FPL');
            w_spl = 1 + 1.2 * strcmp(ec.target, 'SPL');

            plot(axLevel, f(in), ec.fpl_at_ref_db(in, d), '-', 'Color', c, ...
                'LineWidth', w_fpl, 'DisplayName', sprintf('Drv %d FPL', ec.drivers(d)));
            plot(axLevel, f(in), ec.spl_at_ref_db(in, d), ':', 'Color', c, ...
                'LineWidth', w_spl, 'DisplayName', sprintf('Drv %d SPL', ec.drivers(d)));
            if isfield(ec, 'R_raw') && ec.zec_smoothed(d)
                plot(axRefl, f(in), 100 * (1 - abs(ec.R_raw(in, d)).^2), '-', ...
                    'Color', c + (1 - c) * 0.65, 'LineWidth', 0.5, 'HandleVisibility', 'off');
            end
            plot(axRefl, f(in), 100 * (1 - abs(ec.R(in, d)).^2), '-', 'Color', c, 'LineWidth', 1.5, ...
                'DisplayName', sprintf('Drv %d', ec.drivers(d)));

            if has_filter && ec.filter(d).usable
                F = ec.filter(d);
                Hdb = 20 * log10(abs(fft(F.b, nfft)) + eps);
                plot(axFilt, ff, Hdb(1:nfft/2), '-', 'Color', c, 'LineWidth', 1.5, ...
                    'DisplayName', sprintf('Drv %d', ec.drivers(d)));
                plot(axPred, f, F.pred_level_db, '-', 'Color', c, 'LineWidth', 1.5, ...
                    'DisplayName', sprintf('Drv %d', ec.drivers(d)));
                plot(axPred, band, [F.ref_level_db F.ref_level_db], 'k:', ...
                    'HandleVisibility', 'off');
            end
        end
        plot(axRefl, [0.2 8], [0 0], 'k:', 'HandleVisibility', 'off');

        for a = [axLevel axRefl axFilt axPred]
            xlim(a, band);
            legend(a, 'Location', 'best', 'FontSize', 8);
        end
        xlim(axRefl, [0.2 8]);
        ylim(axRefl, [-10 100]);
        axRefl.XTick = [0.25 0.5 1 2 4 8];
        drawnow;
    end

end   % earcal_gui

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function ax = makeAx(parent, row, col, ttl, ylab)
ax = uiaxes(parent, 'XScale', 'log', 'Box', 'on', 'FontSize', 10);
ax.Layout.Row    = row;
ax.Layout.Column = col;
title(ax, ttl);
xlabel(ax, 'Frequency (kHz)');
ylabel(ax, ylab);
grid(ax, 'on');
end

function s = defaultCanal(params, metadata)
s = '';
sp = matlab.lang.makeValidName(lower(char(metadata.species)));
if isfield(params.canal_diam_cm_by_species, sp)
    s = num2str(params.canal_diam_cm_by_species.(sp));
end
end

function d = driversFromDrop(v)
switch v
    case 'Driver 1'; d = 1;
    case 'Driver 2'; d = 2;
    otherwise;       d = [1 2];
end
end

function s = onOff(tf)
if tf
    s = 'on';
else
    s = 'off';
end
end

function s = passStr(tf)
if tf
    s = 'pass';
else
    s = 'CHECK';
end
end

function makeInfoChip(parent, labelStr, valueStr, col)
p = uipanel(parent, 'BorderType', 'none', 'BackgroundColor', 'w');
p.Layout.Row    = 1;
p.Layout.Column = col;
g = uigridlayout(p, [2 1]);
g.RowHeight       = {'1x', '1x'};
g.Padding         = [0 2 0 2];
g.RowSpacing      = 0;
g.BackgroundColor = 'w';
lbl = uilabel(g, 'Text', labelStr, 'FontSize', 9, 'FontColor', [0.55 0.55 0.55]);
lbl.Layout.Row = 1;  lbl.Layout.Column = 1;
val = uilabel(g, 'Text', valueStr, 'FontSize', 12, 'FontWeight', 'bold');
val.Layout.Row = 2;  val.Layout.Column = 1;
end

function a = lfAbs(ec, d)
if isfield(ec, 'absorbance_lf')
    a = ec.absorbance_lf(d);
else
    a = NaN;
end
end

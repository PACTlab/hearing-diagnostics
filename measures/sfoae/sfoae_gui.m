function sfoae_gui(save_dir, metadata)
% SFOAE_GUI  Main swept-SFOAE data collection window.
% Same layout and session/ear-cal handling as dpoae_gui.

if nargin < 2; metadata = []; end
if nargin < 1; save_dir = ''; end

%% --- Session ---
if isempty(save_dir)
    [save_dir, metadata] = session_load_or_create();
    if isempty(save_dir); return; end
end

cfg    = config_load();
params = project_load_defaults('sfoae', metadata.project);

%% --- TDT ---
if params.stub_mode
    tdt = [];
    fprintf('params.stub_mode is true — skipping TDT connection.\n');
else
    tdt = tdt_init(cfg, 'acoustic');
end

ear_cal = [];

state.running   = false;
state.stop_req  = false;
state.stub_mode = isempty(tdt);
if state.stub_mode
    fprintf('SFOAE GUI running in stub mode — no hardware connected.\n');
end

%% --- Main figure ---

fig = uifigure( ...
    'Name',            sprintf('SFOAE — %s', metadata.subject_id), ...
    'Position',        [50 225 1200 750], ...
    'CloseRequestFcn', @(~,~) onCloseRequest());

mainGrid = uigridlayout(fig, [3 1]);
mainGrid.RowHeight   = {52, 140, '1x'};
mainGrid.ColumnWidth = {'1x'};
mainGrid.Padding     = [8 8 8 8];
mainGrid.RowSpacing  = 6;

%% ================================================================
%  ROW 1 — Subject bar
%% ================================================================

subjectPanel = uipanel(mainGrid, 'BorderType', 'line', 'BackgroundColor', 'w');
subjectPanel.Layout.Row    = 1;
subjectPanel.Layout.Column = 1;

subGrid = uigridlayout(subjectPanel, [1 11]);
subGrid.ColumnWidth     = {80, 100, 100, 100, 100, 8, 200, 90, 8, 110, '1x'};
subGrid.Padding         = [10 6 10 6];
subGrid.ColumnSpacing   = 12;
subGrid.BackgroundColor = 'w';

statusLbl = uilabel(subGrid, 'Text', '● Idle', 'FontSize', 13, ...
    'FontWeight', 'bold', 'FontColor', [0.5 0.5 0.5]);
statusLbl.Layout.Row    = 1;
statusLbl.Layout.Column = 1;

gui_makeInfoChip(subGrid, 'Subject',  metadata.subject_id, 2);
gui_makeInfoChip(subGrid, 'Species',  metadata.species,    3);
gui_makeInfoChip(subGrid, 'Operator', metadata.operator,   4);
gui_makeInfoChip(subGrid, 'Date',     metadata.date,       5);

divLbl = uilabel(subGrid, 'Text', '|', 'FontColor', [0.8 0.8 0.8]);
divLbl.Layout.Row    = 1;
divLbl.Layout.Column = 6;

calBadge  = gui_cal_badge('Ear Cal', ear_cal);
earCalLbl = uilabel(subGrid, 'Text', calBadge.text, 'FontSize', 11, ...
    'HorizontalAlignment', 'center', 'BackgroundColor', calBadge.badgeColor, ...
    'FontColor', calBadge.fontColor);
earCalLbl.Layout.Row    = 1;
earCalLbl.Layout.Column = 7;

earCalBtn = uibutton(subGrid, 'Text', 'New Ear Cal', 'ButtonPushedFcn', @(~,~) onEarCal());
earCalBtn.Layout.Row    = 1;
earCalBtn.Layout.Column = 8;

divLbl2 = uilabel(subGrid, 'Text', '|', 'FontColor', [0.8 0.8 0.8]);
divLbl2.Layout.Row    = 1;
divLbl2.Layout.Column = 9;

if state.stub_mode
    stubLbl = uilabel(subGrid, 'Text', '⚠ STUB MODE', 'FontSize', 11, ...
        'FontWeight', 'bold', 'HorizontalAlignment', 'center', ...
        'BackgroundColor', [0.85 0.20 0.10], 'FontColor', [1 1 1]);
    stubLbl.Layout.Row    = 1;
    stubLbl.Layout.Column = 10;
end

btnGrid = uigridlayout(subGrid, [1 2]);
btnGrid.Layout.Row      = 1;
btnGrid.Layout.Column   = 11;
btnGrid.ColumnWidth     = {'1x', '2x'};
btnGrid.Padding         = [0 4 0 4];
btnGrid.ColumnSpacing   = 6;
btnGrid.BackgroundColor = 'w';

quitBtn = uibutton(btnGrid, 'Text', 'Quit SFOAE', 'FontColor', [0.8 0.1 0.1], ...
    'ButtonPushedFcn', @(~,~) onCloseRequest());
quitBtn.Layout.Row    = 1;
quitBtn.Layout.Column = 2;

%% ================================================================
%  ROW 2 — Control panel
%% ================================================================

ctrlPanel = uipanel(mainGrid, 'BorderType', 'line', 'BackgroundColor', 'w');
ctrlPanel.Layout.Row    = 2;
ctrlPanel.Layout.Column = 1;

ctrlGrid = uigridlayout(ctrlPanel, [3 11]);
ctrlGrid.RowHeight       = {'1x', '1x', 20};
ctrlGrid.ColumnWidth     = [repmat({'1x'}, 1, 10), {80}];
ctrlGrid.Padding         = [10 8 10 6];
ctrlGrid.RowSpacing      = 4;
ctrlGrid.ColumnSpacing   = 8;
ctrlGrid.BackgroundColor = 'w';

swept_color = [.85 .37 0];

earDrop      = makeField(ctrlGrid, 'Ear',               1, 1, 'drop', {'Right', 'Left'});
earDrop.Value = itemFor(params.ear, {'Right', 'Left'});
levelProbe   = makeField(ctrlGrid, 'Probe Level (dB)',  1, 2, 'edit', string(params.level_probe_dB));
sweepDir     = makeField(ctrlGrid, 'Sweep Dir',         1, 3, 'drop', {'Down', 'Up'}, swept_color);
sweepDir.Value = ternary(params.sweepDirection == 1, 'Up', 'Down');
sweepType    = makeField(ctrlGrid, 'Log/Linear Sweep',  1, 4, 'drop', {'Log', 'Linear'}, swept_color);
sweepType.Value = itemFor(params.scale, {'Log', 'Linear'});
sweepRate    = makeField(ctrlGrid, 'Sweep Rate',        1, 5, 'edit', string(abs(params.speed)), swept_color);
sweepFmin    = makeField(ctrlGrid, 'Min F (Hz)',        1, 6, 'edit', string(params.min_f_hz), swept_color);
sweepFmax    = makeField(ctrlGrid, 'Max F (Hz)',        1, 7, 'edit', string(params.max_f_hz), swept_color);
sweepBuffDur = makeField(ctrlGrid, 'Buff Dur (ms)',     1, 8, 'edit', string(params.buffdur_ms), swept_color);
sweepCal     = makeField(ctrlGrid, 'Sweep cal',         1, 9, 'drop', {'Filter', 'Amplitude'}, swept_color);
sweepCal.Value = itemFor(params.sweep_cal, {'Filter', 'Amplitude'});

windowDur    = makeField(ctrlGrid, 'Window (ms)',       2, 1, 'edit', string(params.windowDuration_ms));
levelSupp    = makeField(ctrlGrid, 'Supp Level (dB)',   2, 2, 'edit', string(params.level_supp_dB));
suppOffset   = makeField(ctrlGrid, 'Supp offset (Hz)',  2, 3, 'edit', string(params.supp_offset_hz));
trialsField  = makeField(ctrlGrid, 'Trials',            2, 4, 'edit', string(params.trials));

gl = uigridlayout(ctrlGrid, [3 3]);
gl.RowHeight     = {'1x', '1x', 'fit'};
gl.ColumnWidth   = {'1x', 'fit', '1x'};
gl.Layout.Row    = 2;
gl.Layout.Column = 5;
autoStopCheck = uicheckbox(gl, 'Text', 'Auto-stop', 'Value', params.auto_stop, 'FontSize', 11);
autoStopCheck.Layout.Row    = 3;
autoStopCheck.Layout.Column = 2;

runBtn = uibutton(ctrlGrid, 'Text', '▶  Run', 'BackgroundColor', [0.11 0.62 0.46], ...
    'FontColor', [0.88 0.96 0.93], 'FontWeight', 'bold', 'ButtonPushedFcn', @(~,~) onRun());
runBtn.Layout.Row    = 1;
runBtn.Layout.Column = 11;

stopBtn = uibutton(ctrlGrid, 'Text', '■  Stop', 'BackgroundColor', [0.85 0.35 0.18], ...
    'FontColor', [0.98 0.92 0.89], 'FontWeight', 'bold', 'Enable', 'off', ...
    'ButtonPushedFcn', @(~,~) onStop());
stopBtn.Layout.Row    = 2;
stopBtn.Layout.Column = 11;

statusBar = uilabel(ctrlGrid, 'Text', 'Ready.', 'FontSize', 11, 'FontColor', [0.4 0.4 0.4]);
statusBar.Layout.Row    = 3;
statusBar.Layout.Column = [1 7];

paramsBar = uilabel(ctrlGrid, 'Text', sprintf('Parameters from: %s', metadata.project), ...
    'FontSize', 11, 'FontColor', [0.4 0.4 0.4], 'HorizontalAlignment', 'right');
paramsBar.Layout.Row    = 3;
paramsBar.Layout.Column = [8 11];

%% ================================================================
%  ROW 3 — Plots
%% ================================================================

plotGrid = uigridlayout(mainGrid, [1 2]);
plotGrid.ColumnWidth   = {'4x', '1x'};
plotGrid.Layout.Row    = 3;
plotGrid.Layout.Column = 1;
plotGrid.ColumnSpacing = 6;
plotGrid.Padding       = [0 0 0 0];

wavePanel = uipanel(plotGrid, 'BorderType', 'line', 'Title', 'Running average', ...
    'BackgroundColor', 'w');
wavePanel.Layout.Row    = 1;
wavePanel.Layout.Column = 1;

waveGrid = uigridlayout(wavePanel, [1 1]);
waveGrid.Padding         = [8 8 8 8];
waveGrid.BackgroundColor = 'w';

waveAx = uiaxes(waveGrid, 'XLim', [params.min_f_hz, params.max_f_hz], ...
    'YLim', params.amplitude_window_dB, 'Box', 'on', 'FontSize', 11, 'XScale', 'log');
waveAx.Layout.Row    = 1;
waveAx.Layout.Column = 1;
xlabel(waveAx, 'Probe frequency (Hz)');
ylabel(waveAx, 'Level (dB re 20 \muPa RMS)');
hold(waveAx, 'on');

lineSF    = plot(waveAx, NaN, NaN, 'LineWidth', 1.8, 'DisplayName', 'SFOAE');
lineNF    = plot(waveAx, NaN, NaN, 'LineWidth', 1.8, 'DisplayName', 'Noise floor');
lineProbe = plot(waveAx, NaN, NaN, 'LineWidth', 1.8, 'DisplayName', 'Probe');
lineSupp  = plot(waveAx, NaN, NaN, 'LineWidth', 1.8, 'DisplayName', 'Suppressor');
legend(waveAx, 'Location', 'southwest');

plotPanel = uipanel(plotGrid, 'BorderType', 'line', 'Title', 'Plot Options', ...
    'BackgroundColor', 'w');
plotPanel.Layout.Row    = 1;
plotPanel.Layout.Column = 2;

plotOptionsGrid = uigridlayout(plotPanel, [4 2]);
plotOptionsGrid.RowHeight       = {40, 40, '1x', 24};
plotOptionsGrid.ColumnWidth     = {'1x', '1x'};
plotOptionsGrid.Padding         = [8 8 8 8];
plotOptionsGrid.RowSpacing      = 4;
plotOptionsGrid.BackgroundColor = 'w';

viz_xminField = makeField(plotOptionsGrid, 'X Min (Hz)', 1, 1, 'edit', string(params.min_f_hz));
viz_xmaxField = makeField(plotOptionsGrid, 'X Max (Hz)', 1, 2, 'edit', string(params.max_f_hz));
viz_yminField = makeField(plotOptionsGrid, 'Y Min (dB)', 2, 1, 'edit', string(params.amplitude_window_dB(1)));
viz_ymaxField = makeField(plotOptionsGrid, 'Y Max (dB)', 2, 2, 'edit', string(params.amplitude_window_dB(2)));

applyVizBtn = uibutton(plotOptionsGrid, 'Text', 'Apply', 'ButtonPushedFcn', @(~,~) updateVizWindow());
applyVizBtn.Layout.Row    = 4;
applyVizBtn.Layout.Column = [1 2];

refreshEarCalBadge();
earDrop.ValueChangedFcn = @(~,~) refreshEarCalBadge();

%% ================================================================
%  CALLBACKS
%% ================================================================

    function updateVizWindow()
        xmin = str2double(viz_xminField.Value);
        xmax = str2double(viz_xmaxField.Value);
        ymin = str2double(viz_yminField.Value);
        ymax = str2double(viz_ymaxField.Value);
        if ~isnan(xmin) && ~isnan(xmax) && xmax > xmin
            waveAx.XLim = [xmin xmax];
        end
        if ~isnan(ymin) && ~isnan(ymax) && ymax > ymin
            waveAx.YLim = [ymin ymax];
        end
    end

    function onRun()
        if ~state.stub_mode && isempty(tdt)
            % Never fall into stub mode by accident on a hardware rig.
            uialert(fig, 'The RZ6 is not connected. Close and reopen SFOAE.', 'TDT not connected');
            return
        end

        params = readParamsFromGui();
        err    = sfoae_validate_params(params);
        if ~isempty(err)
            uialert(fig, err, 'Invalid parameters');
            return
        end

        % --- In-ear calibration: probe on driver 1, suppressor on driver 2 ---
        ear_cal = [];
        [c1, c2, ecinfo] = sfoae_earcal_context(save_dir, cfg, tdt, params);
        if (isempty(c1) || isempty(c2)) && state.stub_mode
            updateStatus('Stub mode, no ear cal: running uncalibrated.');
        elseif isempty(c1) || isempty(c2)
            uialert(fig, ecinfo.message, 'No usable ear calibration');
            return
        elseif ~isempty(ecinfo.warnings)
            choice = uiconfirm(fig, ...
                sprintf('%s\n\nRun anyway?', strjoin(ecinfo.warnings, '\n')), ...
                'Check the ear calibration', 'Options', {'Run anyway', 'Cancel'}, ...
                'DefaultOption', 2, 'CancelOption', 2, 'Icon', 'warning');
            if strcmp(choice, 'Cancel')
                return
            end
        end
        if ~isempty(c1) && ~isempty(c2)
            ear_cal = struct('probe', c1, 'supp', c2);
        end

        state.running  = true;
        state.stop_req = false;
        setRunning(true);

        set([lineSF lineNF lineProbe lineSupp], 'XData', NaN, 'YData', NaN);
        wavePanel.Title = 'Running average';

        callbacks.update_status   = @(msg) updateStatus(msg);
        callbacks.update_waveform = @(result) updateWaveform(result);
        callbacks.should_stop     = @() state.stop_req;

        try
            metadata = sfoae_run(params, save_dir, metadata, tdt, ear_cal, callbacks);
        catch e
            state.running = false;
            setRunning(false);
            wavePanel.Title = 'Running average';
            if ~isempty(tdt)
                % Reset the hardware, and do not keep a closed handle.
                tdt_close(tdt);
                tdt = [];
                try
                    tdt = tdt_init(cfg, 'acoustic');
                catch e2
                    runBtn.Enable = 'off';
                    updateStatus('TDT not connected. Close and reopen SFOAE.');
                    uialert(fig, sprintf('%s\n\nThe RZ6 could not be reconnected:\n%s', ...
                        e.message, e2.message), 'Acquisition error');
                    return
                end
            end
            uialert(fig, e.message, 'Acquisition error');
            return
        end

        state.running = false;
        setRunning(false);
        wavePanel.Title = 'Average Response';
        updateStatus(sprintf('Done. Total runs this session: %d', metadata.total_runs));
    end

    function onStop()
        state.stop_req = true;
        updateStatus('Stopping after this trial (3 intervals)...');
    end

    function onEarCal()
        if state.running
            uialert(fig, 'Stop the run first.', 'Run in progress');
            return
        end
        if ~isempty(tdt)
            tdt_close(tdt);
            tdt = [];
        end
        runBtn.Enable    = 'off';
        earCalBtn.Enable = 'off';
        updateStatus('Ear cal window is open. Run is disabled until it closes.');
        earcal_gui(save_dir, metadata, @() onEarCalClosed());
    end

    function onEarCalClosed()
        if ~isvalid(fig)
            return
        end
        metadata = session_load(save_dir);
        earCalBtn.Enable = 'on';
        if ~state.stub_mode
            try
                tdt = tdt_init(cfg, 'acoustic');
            catch e
                uialert(fig, sprintf(['Could not reconnect to the RZ6 after the ' ...
                    'ear cal:\n%s\n\nClose and reopen SFOAE.'], e.message), 'TDT not connected');
                updateStatus('TDT not connected. Close and reopen SFOAE.');
                return
            end
        end
        runBtn.Enable = 'on';
        refreshEarCalBadge();
        updateStatus('Ready.');
    end

    function refreshEarCalBadge()
        p = struct('ear', lower(earDrop.Value), 'ear_cal_file', '');
        [c1, c2, ecinfo] = sfoae_earcal_context(save_dir, cfg, tdt, p);
        if isempty(c1) || isempty(c2)
            cal_state = [];
        else
            cal_state = c1;
        end
        earCalLbl.Text            = calBadgeText('Ear cal', cal_state);
        earCalLbl.BackgroundColor = calBadgeColor(cal_state);
        earCalLbl.FontColor       = calBadgeFontColor(cal_state);
        earCalLbl.Tooltip         = ecinfo.message;
    end

    function onCloseRequest()
        sel = uiconfirm(fig, 'End this session and close SFOAE?', 'Quit SFOAE', ...
            'Options', {'Quit', 'Cancel'}, 'DefaultOption', 2, 'CancelOption', 2);
        if strcmp(sel, 'Quit')
            delete(fig);
            if ~isempty(tdt)
                tdt_close(tdt);
            end
        end
    end

%% ================================================================
%  NESTED HELPERS
%% ================================================================

    function p = readParamsFromGui()
        p = project_load_defaults('sfoae', metadata.project);

        p.stim_type         = 'swept';
        p.ear               = lower(earDrop.Value);
        p.level_probe_dB    = str2double(levelProbe.Value);
        p.level_supp_dB     = str2double(levelSupp.Value);
        p.supp_offset_hz    = str2double(suppOffset.Value);
        p.windowDuration_ms = str2double(windowDur.Value);
        p.trials            = str2double(trialsField.Value);
        p.auto_stop         = autoStopCheck.Value;

        p.min_f_hz   = str2double(sweepFmin.Value);
        p.max_f_hz   = str2double(sweepFmax.Value);
        p.scale      = lower(sweepType.Value);
        p.sweep_cal  = lower(sweepCal.Value);
        p.buffdur_ms = str2double(sweepBuffDur.Value);
        switch sweepDir.Value
            case 'Up';   p.sweepDirection =  1;
            case 'Down'; p.sweepDirection = -1;
        end
        % Rate field is a magnitude; the dropdown sets the sign.
        p.speed = abs(str2double(sweepRate.Value)) * p.sweepDirection;
        % Noise frequencies on the side the sweep has already passed.
        p.noisefreqs_multiplier = 1 - p.sweepDirection .* (0.10:0.02:0.16);

        p.viz_xlim = [str2double(viz_xminField.Value) str2double(viz_xmaxField.Value)];
        p.amplitude_window_dB = [str2double(viz_yminField.Value) str2double(viz_ymaxField.Value)];
    end

    function updateStatus(msg)
        statusBar.Text = msg;
    end

    function setRunning(tf)
        if tf
            runBtn.Enable       = 'off';
            stopBtn.Enable      = 'on';
            statusLbl.Text      = '● Running';
            statusLbl.FontColor = [0.11 0.62 0.46];
        else
            runBtn.Enable       = 'on';
            stopBtn.Enable      = 'off';
            statusLbl.Text      = '● Idle';
            statusLbl.FontColor = [0.5 0.5 0.5];
        end
    end

    function updateWaveform(result)
        set(lineSF,    'XData', result.freq_probe, 'YData', result.sf_amp_dB);
        set(lineNF,    'XData', result.freq_probe, 'YData', result.noise_amp_dB);
        set(lineProbe, 'XData', result.freq_probe, 'YData', result.probe_amp_dB);
        set(lineSupp,  'XData', result.freq_probe, 'YData', result.supp_amp_dB);
        wavePanel.Title = sprintf('Running average — %d trials', result.n_trials);
        drawnow;
    end

end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================

function field = makeField(parent, labelStr, row, col, type, default, label_color)
if nargin < 7; label_color = [0.45 0.45 0.45]; end
p = uipanel(parent, 'BorderType', 'none', 'BackgroundColor', 'w');
p.Layout.Row    = row;
p.Layout.Column = col;
g = uigridlayout(p, [2 1]);
g.RowHeight       = {16, '1x'};
g.Padding         = [0 0 0 0];
g.RowSpacing      = 2;
g.BackgroundColor = 'w';
lbl = uilabel(g, 'Text', labelStr, 'FontSize', 10, 'FontColor', label_color);
lbl.Layout.Row    = 1;
lbl.Layout.Column = 1;
switch type
    case 'edit'
        field = uieditfield(g, 'text', 'Value', default);
    case 'drop'
        field = uidropdown(g, 'Items', default);
end
field.Layout.Row    = 2;
field.Layout.Column = 1;
end

function item = itemFor(val, items)
% Dropdown item matching val (case-insensitive), else the first item.
i = find(strcmpi(items, val), 1);
if isempty(i); i = 1; end
item = items{i};
end

function txt = calBadgeText(name, cal)
if isempty(cal); txt = sprintf('%s — none', name); else; txt = sprintf('%s ✓', name); end
end

function c = calBadgeColor(cal)
if isempty(cal); c = [1.0 0.95 0.88]; else; c = [0.88 0.96 0.93]; end
end

function c = calBadgeFontColor(cal)
if isempty(cal); c = [0.52 0.31 0.05]; else; c = [0.07 0.39 0.28]; end
end

function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end

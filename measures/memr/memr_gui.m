function memr_gui(save_dir, metadata)
% MEMR_GUI  For main MEMR data collection

if nargin < 2; metadata = []; end
if nargin < 1; save_dir = ''; end

%% --- Session ---
% Create (or reload) the session file
if isempty(save_dir)
    [save_dir, metadata] = session_load_or_create();
    if isempty(save_dir); return; end
end

%% --- Load the General Config ---
cfg = config_load();

%% --- Default params ---
params = project_load_defaults('memr', metadata.project);

%% --- Connect with TDT

if params.stub_mode
    tdt = [];
    fprintf('params.stub_mode is true — skipping TDT connection.\n');
else
    tdt = tdt_init(cfg, 'acoustic');
end

%% --- Load calibration ---
% Ear cal starts empty — loaded later if run
ear_cal = [];

%% --- State ---
state.running  = false;
state.stop_req = false;
state.stub_mode = isempty(tdt);
prevAxes       = {};

% Show stub mode warning in status bar if active
if state.stub_mode
    fprintf('MEMR GUI running in stub mode — no hardware connected.\n');
end

%% --- Main figure ---

fig = uifigure(...
    'Name',            sprintf('MEMR — %s', metadata.subject_id), ...
    'Position',        [50 50 1200 750], ...
    'CloseRequestFcn', @(~,~) onCloseRequest());

%% ================================================================
%  TOP LEVEL GRID: 3 rows
%  Row 1: subject bar
%  Row 2: control panel
%  Row 3: plots
%% ================================================================

mainGrid = uigridlayout(fig, [3 1]);
mainGrid.RowHeight   = {52, 140, '1x'};
mainGrid.ColumnWidth = {'1x'};
mainGrid.Padding     = [8 8 8 8];
mainGrid.RowSpacing  = 6;

%% ================================================================
%  ROW 1 — Subject bar
%% ================================================================

subjectPanel = uipanel(mainGrid, ...
    'BorderType',      'line', ...
    'BackgroundColor', 'w');
subjectPanel.Layout.Row    = 1;
subjectPanel.Layout.Column = 1;

subGrid = uigridlayout(subjectPanel, [1 10]);
subGrid.ColumnWidth     = {80, 100, 100, 100, 100, 8, 110, 110, 110, '1x'};
subGrid.Padding         = [10 6 10 6];
subGrid.ColumnSpacing   = 12;
subGrid.BackgroundColor = 'w';

% Status indicator
statusLbl = uilabel(subGrid, ...
    'Text',       '● Idle', ...
    'FontSize',   13, ...
    'FontWeight', 'bold', ...
    'FontColor',  [0.5 0.5 0.5]);
statusLbl.Layout.Row    = 1;
statusLbl.Layout.Column = 1;

% Subject info chips — read from metadata
gui_makeInfoChip(subGrid, 'Subject',  metadata.subject_id, 2);
gui_makeInfoChip(subGrid, 'Species',  metadata.species,    3);
gui_makeInfoChip(subGrid, 'Operator', metadata.operator,   4);
gui_makeInfoChip(subGrid, 'Date',     metadata.date,       5);

% Divider
divLbl = uilabel(subGrid, 'Text', '|', 'FontColor', [0.8 0.8 0.8]);
divLbl.Layout.Row    = 1;
divLbl.Layout.Column = 6;

% Cal status badges
calBadge = gui_cal_badge('Ear Cal', ear_cal);
earCalLbl = uilabel(subGrid, ...
    'Text',                calBadge.text, ...
    'FontSize',            11, ...
    'HorizontalAlignment', 'center', ...
    'BackgroundColor',     calBadge.badgeColor, ...
    'FontColor',           calBadge.fontColor);
earCalLbl.Layout.Row    = 1;
earCalLbl.Layout.Column = 7;

earCalBtn = uibutton(subGrid, 'Text', 'New Ear Cal', ...
    'ButtonPushedFcn', @(~,~) onEarCal());
earCalBtn.Layout.Row    = 1;
earCalBtn.Layout.Column = 8;

% Divider
divLbl2 = uilabel(subGrid, 'Text', '|', 'FontColor', [0.8 0.8 0.8]);
divLbl2.Layout.Row    = 1;
divLbl2.Layout.Column = 9;

if state.stub_mode
    stubLbl = uilabel(subGrid, ...
        'Text',                '⚠ STUB MODE', ...
        'FontSize',            11, ...
        'FontWeight',          'bold', ...
        'HorizontalAlignment', 'center', ...
        'BackgroundColor',     [0.85 0.20 0.10], ... yellow % [1.0 0.75 0.00]
        'FontColor',           [1.0 1.0 1.0]);    %  white [0.15 0.10 0.00],
    stubLbl.Layout.Row    = 1;
    stubLbl.Layout.Column = 10;
end

% Buttons
btnGrid = uigridlayout(subGrid, [1 2]);
btnGrid.Layout.Row      = 1;
btnGrid.Layout.Column   = 11;
btnGrid.ColumnWidth     = {'1x', '2x'};
btnGrid.Padding         = [0 4 0 4];
btnGrid.ColumnSpacing   = 6;
btnGrid.BackgroundColor = 'w';

quitBtn = uibutton(btnGrid, 'Text', 'Quit MEMR', ...
    'FontColor',       [0.8 0.1 0.1], ...
    'ButtonPushedFcn', @(~,~) onCloseRequest());
quitBtn.Layout.Row    = 1;
quitBtn.Layout.Column = 2;

%% ================================================================
%  ROW 2 — Control panel
%% ================================================================

ctrlPanel = uipanel(mainGrid, ...
    'BorderType',      'line', ...
    'BackgroundColor', 'w');
ctrlPanel.Layout.Row    = 2;
ctrlPanel.Layout.Column = 1;

ctrlGrid = uigridlayout(ctrlPanel, [3 11]);
ctrlGrid.RowHeight       = {'1x', '1x', 20};
ctrlGrid.ColumnWidth = {'1x', '1x', '1x', '1x','1x', '1x','1x', '1x', '1x', '1x', 80};
ctrlGrid.Padding         = [10 8 10 6];
ctrlGrid.RowSpacing      = 4;
ctrlGrid.ColumnSpacing   = 8;
ctrlGrid.BackgroundColor = 'w';

% Parameter fields
swept_color    = [.85 .37 0];
discrete_color = [0.45 .43 .7];

earDrop      = gui_makeField(ctrlGrid, 'Ear', 1, 1,  'drop', {'Right','Left'});
stimTypeDrop = gui_makeField(ctrlGrid, 'Stim Type', 2, 1,  'drop', {'swept','discrete'});
stimTypeDrop.ValueChangedFcn = @(~,~) onStimTypeChanged();

% Parameters consistent for both swept or discrete
levelRange = gui_makeField(ctrlGrid, 'Level Range (dB)', 1, 4, 'edit', string(params.level_range_db));
maxLevel = gui_makeField(ctrlGrid, 'Max Level (dB)', 1,3, 'edit', string(params.elic_level_top));
elicBandwidth = gui_makeField(ctrlGrid, 'Elicitor Bandwidth (Hz)', 1, 6, 'edit', string(params.elic_bandwidth_hz));
elicCenterFreq = gui_makeField(ctrlGrid, 'Elic. Center Freq (Hz)', 1, 5, 'edit', string(params.elic_fc));
padSamps = gui_makeField(ctrlGrid, 'Pad Samples', 1, 7, 'edit', string(params.pad_samps));
clickSamps = gui_makeField(ctrlGrid, 'Click Samples', 1, 8, 'edit', string(params.click_samps));
clickWinDur = gui_makeField(ctrlGrid, 'Click Window (ms)', 1, 9, 'edit', string(params.click_win_dur_ms));
nTrials = gui_makeField(ctrlGrid, 'Trials (#)', 1, 2, 'edit', string(params.trials));

% Parameter Section for swept
totalDur = gui_makeField(ctrlGrid, 'Sweep Dur (s)', 2, 2, 'edit', string(params.total_duration_s), swept_color);
nBaselineClicks = gui_makeField(ctrlGrid, 'Baseline Clicks (#)', 2, 3, 'edit', string(params.n_baseline_clicks), swept_color);

% Parameter for discrete
riseFallTime = gui_makeField(ctrlGrid, 'Ramp Time (ms)', 2, 6, 'edit', string(params.rise_fall_ms), discrete_color);
elicDur = gui_makeField(ctrlGrid, 'Elic. Dur (ms)', 2, 5, 'edit', string(params.elic_duration_ms), discrete_color);

% autoStopCheck = uicheckbox(ctrlGrid, ...
%     'Text',     'Auto-stop', ...
%     'Value',    params.auto_stop, ...
%     'FontSize', 11);
% autoStopCheck.Layout.Row    = 2;
% autoStopCheck.Layout.Column = 3;

runBtn = uibutton(ctrlGrid, ...
    'Text',            '▶  Run', ...
    'BackgroundColor', [0.11 0.62 0.46], ...
    'FontColor',       [0.88 0.96 0.93], ...
    'FontWeight',      'bold', ...
    'ButtonPushedFcn', @(~,~) onRun());
runBtn.Layout.Row    = 1;
runBtn.Layout.Column = 11;

stopBtn = uibutton(ctrlGrid, ...
    'Text',            '■  Stop', ...
    'BackgroundColor', [0.85 0.35 0.18], ...
    'FontColor',       [0.98 0.92 0.89], ...
    'FontWeight',      'bold', ...
    'Enable',          'off', ...
    'ButtonPushedFcn', @(~,~) onStop());
stopBtn.Layout.Row    = 2;
stopBtn.Layout.Column = 11;

% Status bar
statusBar = uilabel(ctrlGrid, ...
    'Text',      'Ready.', ...
    'FontSize',  11, ...
    'FontColor', [0.4 0.4 0.4]);
statusBar.Layout.Row    = 3;
statusBar.Layout.Column = [1];

% Params file bar
paramsBar = uilabel(ctrlGrid, ...
    'Text',      sprintf('Parameters from: %s', metadata.project), ...
    'FontSize',  11, ...
    'FontColor', [0.4 0.4 0.4], ...
    'HorizontalAlignment', 'right');
paramsBar.Layout.Row    = 3;
paramsBar.Layout.Column = [8 11];
%% ================================================================
%  ROW 3 — Plot
%% ================================================================

plotGrid = uigridlayout(mainGrid, [2 2]);
plotGrid.ColumnWidth = {'2x', '1x'};
plotGrid.RowHeight = {'1x', 100};
plotGrid.Layout.Row    = 3;
plotGrid.Layout.Column = 1;
plotGrid.ColumnSpacing = 6;
plotGrid.Padding       = [0 0 0 0];

%% --- Left col: Current Average Response ---
% Frequency Response panel
freqRespPanel = uipanel(plotGrid, ...
    'BorderType',      'line', ...
    'Title',           'Average Response', ...
    'BackgroundColor', 'w');
freqRespPanel.Layout.Row    = 1;
freqRespPanel.Layout.Column = 1;

freqRespGrid = uigridlayout(freqRespPanel, [1 1]);
freqRespGrid.Padding         = [8 8 8 8];
freqRespGrid.BackgroundColor = 'w';

freqRespAx = uiaxes(freqRespGrid, ...
    'XLim',   params.frequency_window_hz/1000, ...
    'YLim',   params.amplitude_window_dB, ...
    'Box',    'on', ...
    'FontSize', 11, ...
    'XScale','log');
freqRespAx.Layout.Row    = 1;
freqRespAx.Layout.Column = 1;
xlabel(freqRespAx, 'Frequency (kHz)');
ylabel(freqRespAx, '\Delta Amplitude (dB)');
hold(freqRespAx, 'on');

avgLine     = plot(freqRespAx, NaN, NaN, 'LineWidth', 1.8);   % primary line

% Magnitude Change panel avg'd over frequency (for threshold)
threshPanel = uipanel(plotGrid, ...
    'BorderType',      'line', ...
    'Title',           'Change in Abs.', ...
    'BackgroundColor', 'w');
threshPanel.Layout.Row    = 1;
threshPanel.Layout.Column = 2;

% Vizualization Panel
plotPanel = uipanel(plotGrid, ...
    'BorderType',      'line', ...
    'Title',           'Plot Options', ...
    'BackgroundColor', 'w');
plotPanel.Layout.Row    = 2;
plotPanel.Layout.Column = [1,2];

plotOptionsGrid = uigridlayout(plotPanel, [2 5]);
plotOptionsGrid.RowHeight    = {40, 24};
plotOptionsGrid.ColumnWidth = {60, 60, 60, 60, '1x'};
plotOptionsGrid.Padding      = [8 8 8 8];
plotOptionsGrid.RowSpacing   = 4;
plotOptionsGrid.BackgroundColor = 'w';

viz_xminField = gui_makeField(plotOptionsGrid, 'X Min (Hz)', 1, 1, 'edit', ...
    string(params.frequency_window_hz(1)));
viz_xmaxField = gui_makeField(plotOptionsGrid, 'X Max (Hz)', 1, 2, 'edit', ...
    string(params.frequency_window_hz(2)));
viz_yminField = gui_makeField(plotOptionsGrid, 'Y Min (dB)', 1, 3, 'edit', ...
    string(params.amplitude_window_dB(1)));
viz_ymaxField = gui_makeField(plotOptionsGrid, 'Y Max (dB)', 1, 4, 'edit', ...
    string(params.amplitude_window_dB(2)));

applyVizBtn = uibutton(plotOptionsGrid, ...
    'Text',            'Apply', ...
    'ButtonPushedFcn', @(~,~) updateVizWindow());
applyVizBtn.Layout.Row    = 2;
applyVizBtn.Layout.Column = [1 3];

% TODO: Add norms toggle
normsCheck = uicheckbox(plotOptionsGrid, ...
    'Text',     'Plot Norms', ...
    'Value',    0, ...
    'FontSize', 11);
normsCheck.Layout.Row    = 1;
normsCheck.Layout.Column = 5;

%% ================================================================
%  CALLBACKS
%% ================================================================

    function onStimTypeChanged()
        is_swept = strcmp(stimTypeDrop.Value, 'swept');

        swept_fields    = {totalDur, nBaselineClicks};
        discrete_fields = {riseFallTime, elicDur};

        for i = 1:length(swept_fields)
            swept_fields{i}.Enable = onoff(is_swept);
        end
        for i = 1:length(discrete_fields)
            discrete_fields{i}.Enable = onoff(~is_swept);
        end
    end

% Call once to set initial state
onStimTypeChanged();

    function updateVizWindow()
        xmin = str2double(viz_xminField.Value);
        xmax = str2double(viz_xmaxField.Value);
        ymin = str2double(viz_yminField.Value);
        ymax = str2double(viz_ymaxField.Value);
        if ~isnan(xmin) && ~isnan(xmax) && xmax > xmin
            freqRespAx.XLim = [xmin xmax];
        end
        if ~isnan(ymin) && ~isnan(ymax) && ymax > ymin
            freqRespAx.YLim = [ymin ymax];
        end
    end

    function onRun()
        params = readParamsFromGui(); %TODO
        err    = memr_validate_params(params);
        if ~isempty(err)
            uialert(fig, err, 'Invalid parameters');
            return
        end

        % --- In-ear calibration ---
        % probe plays on driver 1 and elicitor on driver 2, both in the same ear.
        ear_cal = [];
        if ismember(lower(params.cal_type), {'fpl', 'spl'})
            [c1, c2, ecinfo] = memr_earcal_context(save_dir, cfg, tdt, params);
            if (isempty(c1) || isempty(c2)) && state.stub_mode
                % dpoae_run runs uncalibrated and marks the saved cal as
                % skipped. The stub ear ignores attenuation anyway.
                updateStatus('Stub mode, no ear cal: running uncalibrated.');
            elseif isempty(c1) || isempty(c2)
                uialert(fig, ecinfo.message, 'No usable ear calibration');
                return
            elseif ~isempty(ecinfo.warnings)
                choice = uiconfirm(fig, ...
                    sprintf('%s\n\nRun anyway?', strjoin(ecinfo.warnings, '\n')), ...
                    'Check the ear calibration', ...
                    'Options', {'Run anyway', 'Cancel'}, ...
                    'DefaultOption', 2, 'CancelOption', 2, 'Icon', 'warning');
                if strcmp(choice, 'Cancel')
                    return
                end
            end
            if ~isempty(c1) && ~isempty(c2)
                ear_cal = struct('f1', c1, 'f2', c2);
            end
        end

        state.running  = true;
        state.stop_req = false;
        setRunning(true);

        % Clear the last run. Discrete results are a few points, so markers.
        if strcmp(params.stim_type, 'discrete')
            mk = 'o';
        else
            mk = 'none';
        end
        set([avgLineDP avgLineNF avgLineF1 avgLineF2], ...
            'XData', NaN, 'YData', NaN, 'Marker', mk);
        wavePanel.Title = 'Running average';

        % Build callbacks
        callbacks.update_status   = @(msg)           updateStatus(msg);
        callbacks.update_waveform = @(result) ...
            updateWaveform(result);
        callbacks.should_stop     = @()              state.stop_req;
        callbacks.update_title = @(msg) setWaveTitle(msg);

        try % Actually run the script here
            metadata = memr_run(params, save_dir, metadata, tdt, ear_cal, callbacks);
        catch e
            if ~isempty(tdt)
                tdt_close(tdt);
            end
            state.running = false;
            setRunning(false);
            freqRespPanel.Title = 'Running average';
            uialert(fig, e.message, 'Acquisition error');
            return
        end

        state.running = false;
        setRunning(false);
        freqRespPanel.Title = 'Average Response';
        updateStatus(sprintf('Done. Total runs this session: %d', ...
            metadata.total_runs));
    end

    function onStop()
        state.stop_req = true;
        updateStatus('Stopping after this rep...');
    end

    function onEarCal()
        if state.running
            uialert(fig, 'Stop the run first.', 'Run in progress');
            return
        end
        % The RZ6 holds one circuit at a time, so release it for the ear
        % cal window and take it back when that window closes.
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
            return          % this window was closed while the ear cal was open
        end
        % The ear cal window saved runs with its own copy of the metadata,
        % so reload the run counter or the next save collides.
        metadata = session_load(save_dir);
        earCalBtn.Enable = 'on';
        if ~state.stub_mode
            try
                tdt = tdt_init(cfg, 'acoustic');
            catch e
                % Keep Run disabled rather than carry on with no hardware.
                uialert(fig, sprintf(['Could not reconnect to the RZ6 after the ' ...
                    'ear cal:\n%s\n\nClose and reopen DPOAE.'], e.message), ...
                    'TDT not connected');
                updateStatus('TDT not connected. Close and reopen DPOAE.');
                return
            end
        end
        runBtn.Enable    = 'on';
        refreshEarCalBadge();
        updateStatus('Ready.');
    end

    function refreshEarCalBadge()
        p = struct('ear', lower(earDrop.Value), 'ear_cal_file', '');
        [c1, c2, ecinfo] = memr_earcal_context(save_dir, cfg, tdt, p);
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
        % TODO: restore before deployment
        % if state.running
        %     uialert(fig, ...
        %         'Stop data collection before quitting.', ...
        %         'Cannot quit');
        %     return
        % end
        sel = uiconfirm(fig, ...
            'End this session and close MEMR?', ...
            'Quit MEMR', ...
            'Options',       {'Quit', 'Cancel'}, ...
            'DefaultOption', 2, ...
            'CancelOption',  2);
        if strcmp(sel, 'Quit')
            % if ~isempty(launcher_fig) && isvalid(launcher_fig)
            %     % Re-enable launcher buttons
            %     buttons = findobj(launcher_fig, 'Type', 'Button');
            %     set(buttons, 'Enable', 'on');
            %     % Keep placeholders disabled
            % end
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
        p = project_load_defaults('memr', metadata.project);

        % --- Shared params ---
        p.stim_type    = lower(stimTypeDrop.Value);
        p.ear          = lower(earDrop.Value);
        p.ratio        = str2double(freqRatio.Value);
        p.level_f1_dB  = str2double(levelf1.Value);
        p.level_f2_dB  = str2double(levelf2.Value);
        p.auto_stop = autoStopCheck.Value;

        % --- Swept-specific params ---
        if strcmp(p.stim_type, 'swept')
            p.min_f2_hz    = str2double(sweepf2min.Value);
            p.max_f2_hz    = str2double(sweepf2max.Value);
            p.speed        = str2double(sweepRate.Value);
            p.scale        = lower(sweepType.Value);   % 'log' or 'linear'
            p.buffdur_ms   = str2double(sweepBuffDur.Value);
            switch sweepDir.Value
                case 'Up';   p.sweepDirection =  1;
                case 'Down'; p.sweepDirection = -1;
            end

            % --- Discrete-specific params ---
        else
            p.duration_ms  = str2double(disDuration.Value);
            p.f2_hz        = str2num(disF2list.Value); %#ok<ST2NM>
        end

        % --- Viz params (display only, not passed to memr_run) ---
        p.viz_xlim = [str2double(viz_xminField.Value) ...
            str2double(viz_xmaxField.Value)];
        p.amplitude_window_dB = [str2double(viz_yminField.Value) ...
            str2double(viz_ymaxField.Value)];

    end

    function updateStatus(msg)
        statusBar.Text = msg;
    end

    function setWaveTitle(msg)
        freqRespPanel.Title = msg;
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

        set(avgLineDP, ...
            'XData', result.freq_f2, 'YData', result.dp_amp_dB);

        set(avgLineNF, ...
            'XData', result.freq_f2, 'YData', result.noise_amp_dB);

        set(avgLineF1, ...
            'XData', result.freq_f1, 'YData', result.f1_amp_dB);

        set(avgLineF2, ...
            'XData', result.freq_f2, 'YData', result.f2_amp_dB);


        drawnow;
    end



end

%% ================================================================
%  LOCAL FUNCTIONS
%% ================================================================


function txt = calBadgeText(name, cal)
if isempty(cal)
    txt = sprintf('%s — none', name);
else
    txt = sprintf('%s ✓', name);
end
end

function c = calBadgeColor(cal)
if isempty(cal)
    c = [1.0 0.95 0.88];
else
    c = [0.88 0.96 0.93];
end
end

function c = calBadgeFontColor(cal)
if isempty(cal)
    c = [0.52 0.31 0.05];
else
    c = [0.07 0.39 0.28];
end
end

function sig = baselineCorrect(sig, t)
pre_stim_idx = t < 0;
if any(pre_stim_idx) && ~all(sig(pre_stim_idx) == 0)
    sig = sig - mean(sig(pre_stim_idx));
end
end

function s = onoff(tf)
if tf; s = 'on'; else; s = 'off'; end
end
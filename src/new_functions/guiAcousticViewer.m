function guiAcousticViewer(data, dataFiltGrid, lowFreq, highFreq, numFreq, varargin)

% guiAcousticViewer - Interactive GUI to explore filtered acoustic signals
%
% Written by GPT-4o // Prompter: Tristan Liardon
%
% This function launches an interactive graphical interface for visualizing
% raw and bandpass-filtered acoustic signals. It allows the user to explore
% signals based on selected source and receiver pairs, and to sweep through
% different frequency filter bands and time windows. Useful for assessing
% the effect of different bandpass ranges on signal quality.

%% Generate frequency vectors
lowVals = linspace(lowFreq(1), lowFreq(2), numFreq);
highVals = linspace(highFreq(1), highFreq(2), numFreq);

%% Setup
[nSeq, nTime, nSrc, nRcv] = size(data);

sourceIndices = 1:nSrc;
receiverIndices = 1:nRcv;
sourceLabels = 0:(nSrc-1);
receiverLabels = 0:(nRcv-1);

if ~isempty(varargin)
    p = inputParser;
    addParameter(p, 'sourceIndices', sourceIndices, @(x) isnumeric(x) && isvector(x));
    addParameter(p, 'receiverIndices', receiverIndices, @(x) isnumeric(x) && isvector(x));
    addParameter(p, 'sourceLabels', sourceLabels, @(x) isnumeric(x) && isvector(x));
    addParameter(p, 'receiverLabels', receiverLabels, @(x) isnumeric(x) && isvector(x));
    parse(p, varargin{:});

    sourceIndices = double(p.Results.sourceIndices(:)');
    receiverIndices = double(p.Results.receiverIndices(:)');
    sourceLabels = double(p.Results.sourceLabels(:)');
    receiverLabels = double(p.Results.receiverLabels(:)');
end

assert(numel(sourceIndices) == numel(sourceLabels), ...
    'guiAcousticViewer:SourceMaskSizeMismatch', ...
    'sourceIndices and sourceLabels must have the same length.')
assert(numel(receiverIndices) == numel(receiverLabels), ...
    'guiAcousticViewer:ReceiverMaskSizeMismatch', ...
    'receiverIndices and receiverLabels must have the same length.')

% Default values
iseq = 1;
tStart = 1;
tEnd = nTime;

%% Create GUI components
f = uifigure('Name', 'Acoustic Signal Viewer', 'Position', [100 100 1000 600]);

uitSrc = uitable(f, 'Data', num2cell(sourceLabels(:)), 'ColumnName', {"Source"}, ...
    'Position', [20 300 100 250], 'ColumnEditable', false, 'CellSelectionCallback', @updateFromTables);

uitRcv = uitable(f, 'Data', num2cell(receiverLabels(:)), 'ColumnName', {"Receiver"}, ...
    'Position', [20 30 100 250], 'ColumnEditable', false, 'CellSelectionCallback', @updateFromTables);

uilabel(f, 'Position', [150 510 100 22], 'Text', 'Low freq (Hz)');
sldLow = uislider(f, 'Position', [250 520 200 3], 'Limits', [1 numFreq], 'Value', 1);
sldLow.MajorTicks = 1:numFreq;
sldLow.MajorTickLabels = compose('%.0f', lowVals);

uilabel(f, 'Position', [470 510 100 22], 'Text', 'High freq (Hz)');
sldHigh = uislider(f, 'Position', [570 520 200 3], 'Limits', [1 numFreq], 'Value', numFreq);
sldHigh.MajorTicks = 1:numFreq;
sldHigh.MajorTickLabels = compose('%.0f', highVals);

uilabel(f, 'Position', [150 470 80 22], 'Text', 'Start idx');
edtStart = uieditfield(f, 'numeric', 'Position', [230 470 80 22], 'Value', tStart);

uilabel(f, 'Position', [330 470 80 22], 'Text', 'End idx');
edtEnd = uieditfield(f, 'numeric', 'Position', [410 470 80 22], 'Value', tEnd);

ax = uiaxes(f, 'Position', [150 30 800 400]);
title(ax, 'Signal Comparison')
xlabel(ax, 'Sample index')
ylabel(ax, 'Amplitude')

selectedSrcRow = 1;
selectedRcvRow = 1;

    function updatePlot()
        lowIdx = round(sldLow.Value);
        highIdx = round(sldHigh.Value);

        t1 = max(1, round(edtStart.Value));
        t2 = min(nTime, round(edtEnd.Value));

        if t1 >= t2
            cla(ax);
            title(ax, 'Invalid time window');
            return;
        end

        if lowVals(lowIdx) >= highVals(highIdx)
            cla(ax);
            title(ax, 'Invalid frequency range');
            return;
        end

        selectedSrcRow = min(selectedSrcRow, numel(sourceIndices));
        selectedRcvRow = min(selectedRcvRow, numel(receiverIndices));

        dataSrc = sourceIndices(selectedSrcRow);
        dataRcv = receiverIndices(selectedRcvRow);

        yRaw = squeeze(data(iseq, :, dataSrc, dataRcv));
        yFilt = squeeze(dataFiltGrid{lowIdx, highIdx}(iseq, :, dataSrc, dataRcv));

        plot(ax, t1:t2, yRaw(t1:t2), 'Color', [0.8 0.8 0.8]); hold(ax, 'on');
        plot(ax, t1:t2, yFilt(t1:t2), 'k'); hold(ax, 'off');
        legend(ax, {'Raw', 'Filtered'});
        title(ax, sprintf('S%d - R%d | %.0f - %.0f Hz', ...
            sourceLabels(selectedSrcRow), receiverLabels(selectedRcvRow), lowVals(lowIdx), highVals(highIdx)))
    end

    function updateFromTables(src, event)
        if isempty(event.Indices)
            return;
        end

        row = event.Indices(1);
        if src == uitSrc
            selectedSrcRow = row;
        elseif src == uitRcv
            selectedRcvRow = row;
        end

        updatePlot();
    end

sldLow.ValueChangedFcn = @(~,~) updatePlot();
sldHigh.ValueChangedFcn = @(~,~) updatePlot();
edtStart.ValueChangedFcn = @(~,~) updatePlot();
edtEnd.ValueChangedFcn = @(~,~) updatePlot();

updatePlot();
end

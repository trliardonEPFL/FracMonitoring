function [figHandle, plotInfo] = plotSourceDistanceMap(sourceIdentifier, varargin)
% plotSourceDistanceMap - Plot traces for one source sorted by S-R distance
%
% GEL - EPFL - 2026
%
% This function loads active acoustic data using the same geometry-aware
% workflow as filterSignals, then plots all receiver traces for one source
% in a stacked view sorted by source-receiver distance.
%
% Example
%   plotSourceDistanceMap(4)
%   plotSourceDistanceMap(4, "SequenceIndex", 3, "TimeRange_us", [20 80])
%
% Required input
%   sourceIdentifier : active source label, data index, or position in the
%                      active source list
%
% Optional name-value inputs
%   "SequenceIndex"          : sequence to plot (default 1)
%   "MaxNumSequences"        : number of sequences to load (default = SequenceIndex)
%   "RawDataDirectory"       : override Data/Raw directory
%   "LocalPositionsFile"     : override Setup/plattens_local_map.xlsx
%   "PlattenLocationsFile"   : override Setup/platten_locations.xlsx
%   "TimeRange_us"           : [tmin tmax] in microseconds
%   "Normalize"              : "each", "global", or "none" (default "each")
%   "AmplitudeScale"         : vertical trace scale (default 0.35)
%   "FigureHandle"           : existing figure handle to reuse

p = inputParser;
addRequired(p, "sourceIdentifier", @(x) isnumeric(x) && isscalar(x));
addParameter(p, "SequenceIndex", 1, @(x) isnumeric(x) && isscalar(x) && x >= 1);
addParameter(p, "MaxNumSequences", [], @(x) isempty(x) || (isnumeric(x) && isscalar(x) && x >= 1));
addParameter(p, "RawDataDirectory", "", @(x) ischar(x) || isstring(x));
addParameter(p, "LocalPositionsFile", "", @(x) ischar(x) || isstring(x));
addParameter(p, "PlattenLocationsFile", "", @(x) ischar(x) || isstring(x));
addParameter(p, "TimeRange_us", [], @(x) isempty(x) || (isnumeric(x) && numel(x) == 2));
addParameter(p, "Normalize", "each", @(x) any(strcmpi(string(x), ["each","global","none"])));
addParameter(p, "AmplitudeScale", 0.35, @(x) isnumeric(x) && isscalar(x) && x > 0);
addParameter(p, "FigureHandle", [], @(x) isempty(x) || isgraphics(x));
parse(p, sourceIdentifier, varargin{:});

sequenceIndex = double(p.Results.SequenceIndex);
maxNumSequences = p.Results.MaxNumSequences;
if isempty(maxNumSequences)
    maxNumSequences = sequenceIndex;
end
maxNumSequences = max(maxNumSequences, sequenceIndex);

rawDataDirectory = string(p.Results.RawDataDirectory);
localPositionsFile = string(p.Results.LocalPositionsFile);
plattenLocationsFile = string(p.Results.PlattenLocationsFile);
timeRangeUs = double(p.Results.TimeRange_us);
normalizeMode = lower(string(p.Results.Normalize));
amplitudeScale = double(p.Results.AmplitudeScale);

repoRoot = findParentWithFolders(fileparts(mfilename('fullpath')), "src");
addpath(genpath(fullfile(repoRoot, "src")), '-begin')

if strlength(rawDataDirectory) == 0
    experimentDirectory = findParentWithFolders(pwd, ["Data","Figures","Setup","Scripts"]);
    rawDataDirectory = fullfile(experimentDirectory, "Data", "Raw");
    setupDirectory = fullfile(experimentDirectory, "Setup");

    if strlength(localPositionsFile) == 0
        localPositionsFile = fullfile(setupDirectory, "plattens_local_map.xlsx");
    end
    if strlength(plattenLocationsFile) == 0
        plattenLocationsFile = fullfile(setupDirectory, "platten_locations.xlsx");
    end
end

loadOptions = buildLoadOptions(localPositionsFile, plattenLocationsFile);
[metadata, data] = getAcousticsData(rawDataDirectory, maxNumSequences, loadOptions{:});

if sequenceIndex > size(data, 1)
    error('plotSourceDistanceMap:SequenceOutOfRange', ...
        'Requested sequence %d but only %d sequence(s) were loaded.', ...
        sequenceIndex, size(data, 1))
end

[~, nTime, nSrc, nRcv] = size(data);
meta = getSequenceMetadata(metadata, sequenceIndex);
Fs = meta.ActiveAcoustic.SamplingFrequency_MHz_ * 1e6;
timeUs = (0:nTime-1) / Fs * 1e6;

[sourceIndices, receiverIndices, sourceLabels, receiverLabels] = ...
    getActiveChannelSelection(metadata, sequenceIndex, nSrc, nRcv);

if isempty(sourceIndices) || isempty(receiverIndices)
    error('plotSourceDistanceMap:NoActiveChannels', ...
        'No active source or receiver channels were found in the metadata.')
end

[sourceRow, sourceDataIndex, sourceLabel] = resolveSource(sourceIdentifier, sourceIndices, sourceLabels);

receiverDistances = computeReceiverDistances(meta.myTransducers, meta.myPlattens, sourceRow, receiverIndices);
[receiverDistances, sortOrder] = sort(receiverDistances, 'ascend');
receiverIndices = receiverIndices(sortOrder);
receiverLabels = receiverLabels(sortOrder);

traces = squeeze(data(sequenceIndex, :, sourceDataIndex, receiverIndices))';
if size(traces, 1) ~= numel(receiverIndices)
    traces = reshape(traces, numel(receiverIndices), []);
end

timeMask = true(size(timeUs));
if ~isempty(timeRangeUs)
    tmin = min(timeRangeUs);
    tmax = max(timeRangeUs);
    timeMask = timeUs >= tmin & timeUs <= tmax;
end

timeUs = timeUs(timeMask);
traces = traces(:, timeMask);
tracesScaled = scaleTraces(traces, normalizeMode, amplitudeScale);

yBase = 1:numel(receiverIndices);

if isempty(p.Results.FigureHandle)
    figHandle = figure('Name', sprintf('Source distance map - S%d', sourceLabel));
else
    figHandle = figure(p.Results.FigureHandle);
    clf(figHandle);
end

ax = axes('Parent', figHandle);
hold(ax, 'on')

for iTrace = 1:size(tracesScaled, 1)
    plot(ax, timeUs, yBase(iTrace) + tracesScaled(iTrace, :), 'k', 'LineWidth', 0.8)
end

set(ax, 'YDir', 'normal')
set(ax, 'YTick', yBase)
set(ax, 'YTickLabel', compose('R%d | %.4g m', receiverLabels(:), receiverDistances(:)))
xlabel(ax, 'Time (\mus)')
ylabel(ax, 'Receiver sorted by distance')
title(ax, sprintf('Seq %d | Source S%d | %d receivers', ...
    sequenceIndex, sourceLabel, numel(receiverIndices)))
grid(ax, 'on')
axis(ax, 'tight')

plotInfo = struct( ...
    'sequenceIndex', sequenceIndex, ...
    'sourceRow', sourceRow, ...
    'sourceDataIndex', sourceDataIndex, ...
    'sourceLabel', sourceLabel, ...
    'receiverIndices', receiverIndices(:), ...
    'receiverLabels', receiverLabels(:), ...
    'receiverDistances_m', receiverDistances(:), ...
    'time_us', timeUs(:), ...
    'traces', traces);
end

function tracesScaled = scaleTraces(traces, normalizeMode, amplitudeScale)
switch normalizeMode
    case "each"
        denom = max(abs(traces), [], 2);
        denom(denom == 0) = 1;
        tracesScaled = traces ./ denom;
    case "global"
        denom = max(abs(traces(:)));
        if denom == 0
            denom = 1;
        end
        tracesScaled = traces ./ denom;
    case "none"
        tracesScaled = traces;
    otherwise
        error('plotSourceDistanceMap:UnknownNormalizeMode', ...
            'Unknown normalization mode "%s".', normalizeMode)
end

tracesScaled = amplitudeScale * tracesScaled;
end

function meta = getSequenceMetadata(metadata, sequenceIndex)
if isstruct(metadata) && isscalar(metadata)
    meta = metadata;
    return;
end

for imeta = 1:numel(metadata)
    seqRange = metadata(imeta).sequences;
    if sequenceIndex >= seqRange(1) && sequenceIndex <= seqRange(2)
        meta = metadata(imeta);
        return;
    end
end

error('plotSourceDistanceMap:MissingSequenceMetadata', ...
    'Could not match sequence %d to its acquisition metadata.', sequenceIndex)
end

function [sourceIndices, receiverIndices, sourceLabels, receiverLabels] = getActiveChannelSelection(metadata, sequenceIndex, nSrc, nRcv)
meta = getSequenceMetadata(metadata, sequenceIndex);
transducers = meta.myTransducers;

sourceChannels = double(transducers.channel(transducers.type == 'S'));
receiverChannels = double(transducers.channel(transducers.type == 'R'));

[sourceIndices, sourceLabels] = mapChannelsToDataIndices(sourceChannels, nSrc, 'plotSourceDistanceMap:SourceChannelOutOfRange');
[receiverIndices, receiverLabels] = mapChannelsToDataIndices(receiverChannels, nRcv, 'plotSourceDistanceMap:ReceiverChannelOutOfRange');
end

function [indices, labels] = mapChannelsToDataIndices(channels, dimSize, errorId)
channels = unique(double(channels(:)), 'stable');

if isempty(channels)
    indices = [];
    labels = [];
    return;
end

if all(channels >= 0) && all(channels < dimSize)
    indices = channels + 1;
    labels = channels;
elseif all(channels >= 1) && all(channels <= dimSize)
    indices = channels;
    labels = channels;
else
    error(errorId, 'Active channel list is incompatible with data dimensions.')
end

indices = reshape(indices, 1, []);
labels = reshape(labels, 1, []);
end

function [sourceRow, sourceDataIndex, sourceLabel] = resolveSource(sourceIdentifier, sourceIndices, sourceLabels)
sourceRow = find(sourceLabels == sourceIdentifier, 1, 'first');

if isempty(sourceRow)
    sourceRow = find(sourceIndices == sourceIdentifier, 1, 'first');
end

if isempty(sourceRow)
    if sourceIdentifier >= 1 && sourceIdentifier <= numel(sourceIndices) && floor(sourceIdentifier) == sourceIdentifier
        sourceRow = sourceIdentifier;
    end
end

if isempty(sourceRow)
    error('plotSourceDistanceMap:UnknownSource', ...
        ['Source %d was not found in the active source list.\n' ...
         'Active source labels: %s\n' ...
         'Active source data indices: %s\n' ...
         'You can pass either a source label, a data index, or the position within the active source list.'], ...
        sourceIdentifier, mat2str(sourceLabels), mat2str(sourceIndices))
end

sourceDataIndex = sourceIndices(sourceRow);
sourceLabel = sourceLabels(sourceRow);
end

function receiverDistances = computeReceiverDistances(transducers, plattens, sourceRow, receiverDataIndices)
xyzTransd = calc_global_coord(transducers, plattens);

sourceObjectIndex = sourceRow;
receiverObjectIndices = transducers.n_sources + receiverDataIndices(:);

if sourceObjectIndex < 1 || sourceObjectIndex > size(xyzTransd, 1)
    error('plotSourceDistanceMap:SourceGeometryIndexOutOfRange', ...
        'Computed source geometry index %d is out of range.', sourceObjectIndex)
end

if any(receiverObjectIndices < 1) || any(receiverObjectIndices > size(xyzTransd, 1))
    error('plotSourceDistanceMap:ReceiverGeometryIndexOutOfRange', ...
        ['Computed receiver geometry indices are out of range.\n' ...
         'Receiver data indices: %s\n' ...
         'Computed receiver geometry indices: %s'], ...
        mat2str(receiverDataIndices(:)'), mat2str(receiverObjectIndices(:)'))
end

sourceXYZ = xyzTransd(sourceObjectIndex, :);
receiverXYZ = xyzTransd(receiverObjectIndices, :);
deltaXYZ = receiverXYZ - sourceXYZ;
receiverDistances = sqrt(sum(deltaXYZ.^2, 2));
end

function loadOptions = buildLoadOptions(localPositionsFile, plattenLocationsFile)
hasLocalPositions = strlength(localPositionsFile) > 0 && isfile(localPositionsFile);
hasPlattenLocations = strlength(plattenLocationsFile) > 0 && isfile(plattenLocationsFile);

if hasLocalPositions && hasPlattenLocations
    loadOptions = { ...
        "localPositionsFile", char(localPositionsFile), ...
        "plattenLocationsFile", char(plattenLocationsFile)};
elseif ~hasLocalPositions && ~hasPlattenLocations
    loadOptions = {};
else
    error('plotSourceDistanceMap:IncompleteSetupFiles', ...
        ['Found only one setup Excel file. Provide both "%s" and "%s", ', ...
         'or remove both to use legacy JSON-only loading.'], ...
        localPositionsFile, plattenLocationsFile)
end
end

function parentDir = findParentWithFolders(startDir, requiredFolderNames)
requiredFolderNames = string(requiredFolderNames(:));
currentDir = string(startDir);

while true
    hasAll = true;
    for iFolder = 1:numel(requiredFolderNames)
        if ~isfolder(fullfile(currentDir, requiredFolderNames(iFolder)))
            hasAll = false;
            break
        end
    end

    if hasAll
        parentDir = char(currentDir);
        return
    end

    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error("Could not find a parent directory containing: %s", strjoin(requiredFolderNames, ", "));
    end

    currentDir = nextDir;
end
end

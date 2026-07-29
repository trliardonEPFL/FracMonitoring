%% checkAcousticPositions.m
% -----------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Purpose
%   This script checks whether passive acoustic sensor positions are correctly
%   defined and mapped from local platten coordinates to global specimen
%   coordinates.
%
% Workflow
%   1) Load the experiment metadata from JSON
%   2) Load local hole coordinates from an Excel workbook
%   3) Load platten mounting information (face, rotation, offsets)
%   4) Convert all hole positions to global XYZ coordinates
%   5) Identify which holes correspond to passive sensors
%   6) Match the passive sensors actually used in the acquisition system
%      and attach their channel numbers
%   7) Export the used passive sensor coordinates by channel
%   8) Produce several plots to visually verify:
%        - all acoustic holes
%        - active holes only
%        - passive holes only
%        - used passive sensors with channel numbers
%        - per-face views for used passive sensors
%
% Inputs
%   Setup/plattens_local_map.xlsx
%       Local hole coordinates for each platten, one sheet per platten
%
%   Setup/reference_metadata.json
%       Reference metadata, including passive sensor assignment
%
%   Setup/platten_locations.xlsx
%       Mounting information used to transform local platten coordinates
%       into specimen-global coordinates
%
% Outputs
%   sensors_xyz_by_channel.csv
%       CSV file containing X, Y, Z coordinates of the used passive sensors,
%       sorted by acquisition channel
%
% Coordinate convention
%   Global coordinates are expressed in a cube reference frame with origin at
%   the South-West-Bottom corner of the specimen.
%
% Notes
%   - The passive hole list is manually defined in this script.
%   - The plotting section is intended for visual validation only.
%   - Plotting geometry is derived from the loaded block dimensions.
% -----------------------------------------------------------------------------

%% Initialization
close all
clearvars
clc

slash = filesep; %#ok<NASGU>

% Locate current script and project folders
scriptPath = matlab.desktop.editor.getActiveFilename;
scriptFolder = fileparts(scriptPath);

% Find experiment root and shared repository root
experimentDirectory = findParentWithFolders(scriptFolder, ["Data","Figures","Setup","Scripts"]);
repoRoot = findParentWithFolders(scriptFolder, ["src"]);

% Add shared source code to path
addpath(genpath(fullfile(repoRoot, "src")));

% Build common project paths
dataDirectory          = fullfile(experimentDirectory, "Data");
processedDataDirectory = fullfile(dataDirectory, "Processed"); %#ok<NASGU>
figureDirectory        = fullfile(experimentDirectory, "Figures"); %#ok<NASGU>
setupDirectory         = fullfile(experimentDirectory, "Setup");

clear scriptPath

%% [USER INPUT] - Files and options

% File containing local hole coordinates for each platten
localPositionsFilename = "plattens_local_map.xlsx";

% JSON metadata file for the sample / setup
jsonFilename = "reference_metadata.json";

% File describing on which specimen face each platten is mounted
plattensLocationsFilename = "platten_locations.xlsx";

%% Load JSON and local/global position information

% Load metadata from JSON
% Expected outputs include passive sensor information used later to link
% platten-hole pairs to acquisition channels.
[jsonhdr, active, plattens, block, passive] = load_header(setupDirectory + slash + jsonFilename, ...
    "localPositionsFile",setupDirectory + slash + localPositionsFilename, ...
    "plattenLocationsFile",setupDirectory + slash + plattensLocationsFilename);

% Load all local hole positions from the Excel workbook.
% Each sheet corresponds to one platten and contains local x-y hole positions.
allEntities = loadSensorHolesFromExcel(fullfile(setupDirectory, localPositionsFilename));

% Load and standardize the mapping from platten coordinates to specimen faces.
platten2faceTable = readtable(fullfile(setupDirectory, plattensLocationsFilename), ...
    "PreserveVariableNames", true);
platten2faceTable = standardizePlattenPoseTable(platten2faceTable);

%% Convert all local hole positions to global specimen coordinates

% Characteristic specimen size used by the geometric transformation
L = 125;

% Convert all hole locations from platten-local coordinates to global XYZ
sensorsGlobal = computeGlobalCoordinates(allEntities, platten2faceTable, L);

%% Match the passive sensors actually used in the experiment

usedSensors = buildUsedSensorsTable(sensorsGlobal, passive);

% Export only XYZ coordinates, sorted by channel
T = usedSensors(:,["X","Y","Z"]);
writetable(T, "sensors_xyz_by_channel.csv", ...
    "Delimiter", ",", ...
    "WriteVariableNames", false);

%% Match the active sensors actually used in the experiment

usedActiveSensors = buildUsedSensorsTable(sensorsGlobal, active);

% % Export only XYZ coordinates, sorted by channel
% T = usedActiveSensors(:,["X","Y","Z"]);
% writetable(T, "sensors_xyz_by_channel.csv", ...
%     "Delimiter", ",", ...
%     "WriteVariableNames", false);

%% Manually define which holes are passive

% Manual list of passive sensor holes, defined as:
%   column 1: platten name
%   column 2: local hole ID
%
% This list is used to classify all holes into passive vs active.
passiveHoleList = ...
    {"O",1;
     "O",5;
     "O",9;
     "P",1;
     "P",5;
     "P",9;
     "Q",1;
     "Q",5;
     "Q",9;
     "R",1;
     "R",5;
     "R",9;
     "S",1;
     "S",3;
     "S",5;
     "S",7;
     "S",9;
     "T",1;
     "T",3;
     "T",5;
     "T",7;
     "T",9};

% Initialize passive / active flags for every hole
sensorsGlobal.isPassive = false(height(sensorsGlobal), 1);

% Mark holes that belong to the passive hole list
for iPassive = 1:size(passiveHoleList, 1)
    isThisPlatten = sensorsGlobal.Platten == passiveHoleList{iPassive, 1};
    isThisHole    = sensorsGlobal.ID == passiveHoleList{iPassive, 2};

    % A row is passive only if both platten and hole ID match
    currentFound = isThisPlatten & isThisHole;
    sensorsGlobal.isPassive(currentFound) = true;
end

% Everything else is considered active
sensorsGlobal.isActive = ~sensorsGlobal.isPassive;

%% Define specimen geometry for 3D plotting

% Block origin at South-West-Bottom corner
origin = [0, 0, 0];

% Convert block dimensions from m to mm for plotting
blockSizeMm = 1e3 .* reshape(block.sizes, 1, []);
Lx = blockSizeMm(1);
Ly = blockSizeMm(2);
Lz = blockSizeMm(3);

assert(all(isfinite(blockSizeMm)) && all(blockSizeMm > 0), ...
    "Block dimensions must be positive and finite.");

% Vertices of the specimen
v = origin + [ ...
    0   0   0;    % 1
    Lx  0   0;    % 2
    Lx  Ly  0;    % 3
    0   Ly  0;    % 4
    0   0   Lz;   % 5
    Lx  0   Lz;   % 6
    Lx  Ly  Lz;   % 7
    0   Ly  Lz];  % 8

faces = [
    1 2 3 4;
    5 6 7 8;
    1 2 6 5;
    2 3 7 6;
    3 4 8 7;
    4 1 5 8];

plotPadding = max(20, 0.2 * max(blockSizeMm));
xPlotLimits = [-plotPadding, Lx + plotPadding];
yPlotLimits = [-plotPadding, Ly + plotPadding];
zPlotLimits = [-plotPadding, Lz + plotPadding];
faceTolerance = 1e-6;
faceOutlineEW = [0,0; Ly,0; Ly,Lz; 0,Lz];
faceOutlineNS = [0,0; Lx,0; Lx,Lz; 0,Lz];
faceOutlineTB = [0,0; Lx,0; Lx,Ly; 0,Ly];

% Extract global coordinates for shorter plotting commands
X = sensorsGlobal.X;
Y = sensorsGlobal.Y;
Z = sensorsGlobal.Z;
allActiveSensors = sensorsGlobal(sensorsGlobal.isActive, :);
allPassiveSensors = sensorsGlobal(sensorsGlobal.isPassive, :);

% Text shift to be readable and not in front of the hole
text_shift = max(3, 0.04 * max(blockSizeMm));

%% Plot all acoustic holes

figure
hold on

% Active holes in red
hActive = plot3( ...
    X(sensorsGlobal.isActive), ...
    Y(sensorsGlobal.isActive), ...
    Z(sensorsGlobal.isActive));
hActive.Marker = "o";
hActive.MarkerFaceColor = "red";
hActive.MarkerEdgeColor = "red";
hActive.LineStyle = "none";

% Passive holes in blue
hPassive = plot3( ...
    X(sensorsGlobal.isPassive), ...
    Y(sensorsGlobal.isPassive), ...
    Z(sensorsGlobal.isPassive));
hPassive.Marker = "o";
hPassive.MarkerFaceColor = "blue";
hPassive.MarkerEdgeColor = "blue";
hPassive.LineStyle = "none";

% Label every hole with its local ID
for iHole = 1:height(sensorsGlobal)
    text(X(iHole) + text_shift, Y(iHole) + text_shift, ...
        Z(iHole) + text_shift, num2str(sensorsGlobal.ID(iHole)));
end

% Draw transparent specimen geometry
patch("Vertices", v, "Faces", faces, ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Axis formatting
xlim(xPlotLimits)
ylim(yPlotLimits)
zlim(zPlotLimits)
axis equal
grid on
xlabel("Easting")
ylabel("Northing")
zlabel("Top")
title("All acoustic holes")

%% Plot all active holes only

figure
hold on

% Plot active holes only
hActive = plot3( ...
    X(sensorsGlobal.isActive), ...
    Y(sensorsGlobal.isActive), ...
    Z(sensorsGlobal.isActive));
hActive.Marker = "o";
hActive.MarkerFaceColor = "red";
hActive.MarkerEdgeColor = "red";
hActive.LineStyle = "none";

% Extract active subset for labels
XAct = X(sensorsGlobal.isActive);
YAct = Y(sensorsGlobal.isActive);
ZAct = Z(sensorsGlobal.isActive);
idAct = sensorsGlobal.ID(sensorsGlobal.isActive);

% Label active holes by local ID
for iHole = 1:numel(XAct)
    text(XAct(iHole) + text_shift, YAct(iHole) + text_shift, ...
        ZAct(iHole) + text_shift, num2str(idAct(iHole)));
end

% Draw specimen geometry
patch("Vertices", v, "Faces", faces, ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Axis formatting
xlim(xPlotLimits)
ylim(yPlotLimits)
zlim(zPlotLimits)
axis equal
grid on
xlabel("Easting")
ylabel("Northing")
zlabel("Top")
title("Active holes only")

%% Plot all passive holes only

figure
hold on

% Plot passive holes only
hPassive = plot3( ...
    X(sensorsGlobal.isPassive), ...
    Y(sensorsGlobal.isPassive), ...
    Z(sensorsGlobal.isPassive));
hPassive.Marker = "o";
hPassive.MarkerFaceColor = "blue";
hPassive.MarkerEdgeColor = "blue";
hPassive.LineStyle = "none";

% Extract passive subset for labels
XPas = X(sensorsGlobal.isPassive);
YPas = Y(sensorsGlobal.isPassive);
ZPas = Z(sensorsGlobal.isPassive);
idPas = sensorsGlobal.ID(sensorsGlobal.isPassive);

% Label passive holes by local ID
for iHole = 1:numel(XPas)
    text(XPas(iHole) + text_shift, YPas(iHole) + text_shift, ...
        ZPas(iHole) + text_shift, num2str(idPas(iHole)));
end

% Draw specimen geometry
patch("Vertices", v, "Faces", faces, ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Axis formatting
xlim(xPlotLimits)
ylim(yPlotLimits)
zlim(zPlotLimits)
axis equal
grid on
xlabel("Easting")
ylabel("Northing")
zlabel("Top")
title("Passive holes only")

%% Plot used active holes with acquisition channels

figure
hold on

% Draw transparent specimen geometry
patch("Vertices", v, "Faces", faces, ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Plot matched passive sensors
if ~isempty(usedActiveSensors)
    hActiveCh = plot3(usedActiveSensors.X, usedActiveSensors.Y, usedActiveSensors.Z);
    hActiveCh.Marker = "o";
    hActiveCh.MarkerFaceColor = "red";
    hActiveCh.MarkerEdgeColor = "red";
    hActiveCh.LineStyle = "none";
end

% Label each used passive sensor with its channel number
for iSensor = 1:height(usedActiveSensors)
    text(usedActiveSensors.X(iSensor) + text_shift, usedActiveSensors.Y(iSensor) + text_shift...
        , usedActiveSensors.Z(iSensor) + text_shift, num2str(usedActiveSensors.channel(iSensor)));
end

% Axis formatting
xlim(xPlotLimits)
ylim(yPlotLimits)
zlim(zPlotLimits)
axis equal
grid on
xlabel("Easting")
ylabel("Northing")
zlabel("Top")
title("Used active holes with channel numbers")

%% Plot used passive holes with acquisition channels

figure
hold on

% Draw transparent specimen geometry
patch("Vertices", v, "Faces", faces, ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Plot matched passive sensors
if ~isempty(usedSensors)
    hPassiveCh = plot3(usedSensors.X, usedSensors.Y, usedSensors.Z);
    hPassiveCh.Marker = "o";
    hPassiveCh.MarkerFaceColor = "blue";
    hPassiveCh.MarkerEdgeColor = "blue";
    hPassiveCh.LineStyle = "none";
end

% Label each used passive sensor with its channel number
for iSensor = 1:height(usedSensors)
    text(usedSensors.X(iSensor) + text_shift, usedSensors.Y(iSensor) + text_shift...
        , usedSensors.Z(iSensor) + text_shift, num2str(usedSensors.channel(iSensor)));
end

% Axis formatting
xlim(xPlotLimits)
ylim(yPlotLimits)
zlim(zPlotLimits)
axis equal
grid on
xlabel("Easting")
ylabel("Northing")
zlabel("Top")
title("Used passive holes with channel numbers")

%% Plot used passive sensors on East face

figure
hold on

patch("Vertices", faceOutlineEW, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Sensors on East face are those with X = L
plotFaceSensorMarkers(allActiveSensors, "E", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "E", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedSensors, "E", "blue", 7, text_shift);

xlim(yPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("North")
ylabel("Top")
title("East face - Looking West")
plotUsedFaceSensors3D(sensorsGlobal, usedSensors, "E", "blue", 7, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used passive sensors");

%% Plot used passive sensors on West face

figure
hold on

patch("Vertices", faceOutlineEW, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Sensors on West face are those with X = 0
plotFaceSensorMarkers(allActiveSensors, "W", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "W", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedSensors, "W", "blue", 7, text_shift);

xlim(yPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("North")
ylabel("Top")
title("West face - Looking West")
plotUsedFaceSensors3D(sensorsGlobal, usedSensors, "W", "blue", 7, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used passive sensors");

%% Plot used passive sensors on North face

figure
hold on

patch("Vertices", faceOutlineNS, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Sensors on North face are those with Y = L
plotFaceSensorMarkers(allActiveSensors, "N", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "N", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedSensors, "N", "blue", 7, text_shift);

xlim(xPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("Top")
title("North face - Looking North")
plotUsedFaceSensors3D(sensorsGlobal, usedSensors, "N", "blue", 7, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used passive sensors");

%% Plot used passive sensors on South face

figure
hold on

patch("Vertices", faceOutlineNS, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Sensors on South face are those with Y = 0
plotFaceSensorMarkers(allActiveSensors, "S", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "S", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedSensors, "S", "blue", 7, text_shift);

xlim(xPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("Top")
title("South face - Looking North")
plotUsedFaceSensors3D(sensorsGlobal, usedSensors, "S", "blue", 7, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used passive sensors");

%% Plot used passive sensors on Top face

figure
hold on

patch("Vertices", faceOutlineTB, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Sensors on Top face are those with Z = L
plotFaceSensorMarkers(allActiveSensors, "T", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "T", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedSensors, "T", "blue", 7, text_shift);

xlim(xPlotLimits)
ylim(yPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("North")
title("Top face - Looking Down")
plotUsedFaceSensors3D(sensorsGlobal, usedSensors, "T", "blue", 7, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used passive sensors");

%% Plot used passive sensors on Bottom face

figure
hold on

patch("Vertices", faceOutlineTB, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

% Sensors on Bottom face are those with Z = 0
plotFaceSensorMarkers(allActiveSensors, "B", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "B", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedSensors, "B", "blue", 7, text_shift);

xlim(xPlotLimits)
ylim(yPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("North")
title("Bottom face - Looking Up")
plotUsedFaceSensors3D(sensorsGlobal, usedSensors, "B", "blue", 7, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used passive sensors");

%% Plot used active sensors on East face

figure
hold on

patch("Vertices", faceOutlineEW, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

plotFaceSensorMarkers(allActiveSensors, "E", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "E", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedActiveSensors, "E", "red", 5, text_shift);

xlim(yPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("North")
ylabel("Top")
title("Active sensors on East face - Looking West")
plotUsedFaceSensors3D(sensorsGlobal, usedActiveSensors, "E", "red", 5, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used active sensors");

%% Plot used active sensors on West face

figure
hold on

patch("Vertices", faceOutlineEW, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

plotFaceSensorMarkers(allActiveSensors, "W", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "W", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedActiveSensors, "W", "red", 5, text_shift);

xlim(yPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("North")
ylabel("Top")
title("Active sensors on West face - Looking West")
plotUsedFaceSensors3D(sensorsGlobal, usedActiveSensors, "W", "red", 5, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used active sensors");

%% Plot used active sensors on North face

figure
hold on

patch("Vertices", faceOutlineNS, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

plotFaceSensorMarkers(allActiveSensors, "N", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "N", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedActiveSensors, "N", "red", 5, text_shift);

xlim(xPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("Top")
title("Active sensors on North face - Looking North")
plotUsedFaceSensors3D(sensorsGlobal, usedActiveSensors, "N", "red", 5, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used active sensors");

%% Plot used active sensors on South face

figure
hold on

patch("Vertices", faceOutlineNS, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

plotFaceSensorMarkers(allActiveSensors, "S", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "S", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedActiveSensors, "S", "red", 5, text_shift);

xlim(xPlotLimits)
ylim(zPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("Top")
title("Active sensors on South face - Looking North")
plotUsedFaceSensors3D(sensorsGlobal, usedActiveSensors, "S", "red", 5, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used active sensors");

%% Plot used active sensors on Top face

figure
hold on

patch("Vertices", faceOutlineTB, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

plotFaceSensorMarkers(allActiveSensors, "T", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "T", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedActiveSensors, "T", "red", 5, text_shift);

xlim(xPlotLimits)
ylim(yPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("North")
title("Active sensors on Top face - Looking Down")
plotUsedFaceSensors3D(sensorsGlobal, usedActiveSensors, "T", "red", 5, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used active sensors");

%% Plot used active sensors on Bottom face

figure
hold on

patch("Vertices", faceOutlineTB, ...
    "Faces", [1,2,3,4], ...
    "FaceColor", "k", "FaceAlpha", 0.05, ...
    "EdgeColor", "k");

plotFaceSensorMarkers(allActiveSensors, "B", "red", 5, "none", 0.5);
plotFaceSensorMarkers(allPassiveSensors, "B", "blue", 7, "none", 0.5);
plotUsedFaceSensors(usedActiveSensors, "B", "red", 5, text_shift);

xlim(xPlotLimits)
ylim(yPlotLimits)
axis equal
gca.PlotBoxAspectRatio = [1,1];
grid on
xlabel("East")
ylabel("North")
title("Active sensors on Bottom face - Looking Up")
plotUsedFaceSensors3D(sensorsGlobal, usedActiveSensors, "B", "red", 5, ...
    text_shift, v, faces, xPlotLimits, yPlotLimits, zPlotLimits, "Used active sensors");

%% Export passive sensor coordinates by channel

% Build a headerless numeric matrix indexed by channel. Missing channels
% remain [0, 0, 0]. Support metadata numbered from either channel 0 or 1.
passiveChannels = usedSensors.channel;
assert(all(passiveChannels == fix(passiveChannels) & passiveChannels >= 0), ...
    "Passive sensor channels must be nonnegative integers.");
assert(numel(unique(passiveChannels)) == numel(passiveChannels), ...
    "Passive sensor channels must be unique.");

if isempty(passiveChannels)
    passiveSensorCoordinates = zeros(0, 3);
else
    if any(passiveChannels == 0)
        rowIndices = passiveChannels + 1;
    else
        rowIndices = passiveChannels;
    end

    passiveSensorCoordinates = zeros(max(rowIndices), 3);
    passiveSensorCoordinates(rowIndices, :) = usedSensors{:, ["X", "Y", "Z"]};
end

passiveCoordinatesFilename = fullfile(setupDirectory, ...
    "passive_sensors_xyz_by_channel.csv");
writematrix(passiveSensorCoordinates, passiveCoordinatesFilename);

%% Functions

function parentDir = findParentWithFolders(startDir, requiredFolderNames)
% findParentWithFolders - Locate a parent directory containing specific folders

currentDir = startDir;

while true
    ok = true;

    for k = 1:numel(requiredFolderNames)
        if ~isfolder(fullfile(currentDir, requiredFolderNames(k)))
            ok = false;
            break
        end
    end

    if ok
        parentDir = currentDir;
        return
    end

    nextDir = fileparts(currentDir);

    if isempty(nextDir) || strcmp(nextDir, currentDir)
        error("Could not find a parent directory containing: %s", ...
            strjoin(requiredFolderNames, ", "));
    end

    currentDir = nextDir;
end
end

function sensorHoles = loadSensorHolesFromExcel(xlsxPath)
% loadSensorHolesFromExcel - Read all platten sheets from an Excel workbook
%
% Output
%   sensorHoles : table with variables
%       - Platten   (string)
%       - ID        (double)
%       - x         (double)
%       - y         (double)

arguments
    xlsxPath (1,1) string
end

if ~isfile(xlsxPath)
    error("File not found: %s", xlsxPath);
end

sheets = sheetnames(xlsxPath);
if isempty(sheets)
    error("No sheets found in: %s", xlsxPath);
end

required = ["ID","x","y"];

% sensorHoles = table( ...
%     strings(0,1), zeros(0,1), zeros(0,1), zeros(0,1), ...
%     "VariableNames", {"Platten","ID","x","y"});

sensorHoles = table('Size', [0 4], ...
    'VariableTypes', {'string','double','double','double'}, ...
    'VariableNames', {'Platten','ID','x','y'});

for iSheet = 1:numel(sheets)
    sh = string(sheets(iSheet));

    % Detect import options for the current sheet
    opts = detectImportOptions(xlsxPath, "Sheet", sh, ...
        "PreserveVariableNames", true);

    % Find required columns case-insensitively
    vnames = string(opts.VariableNames);
    map = strings(size(required));

    for k = 1:numel(required)
        hit = find(strcmpi(vnames, required(k)), 1, "first");
        if ~isempty(hit)
            map(k) = vnames(hit);
        end
    end

    % Stop if one required column is missing
    if any(map == "")
        missing = strjoin(required(map == ""), ", ");
        error('Sheet "%s" is missing required column(s): %s', sh, missing);
    end

    % Read only the required columns
    opts.SelectedVariableNames = cellstr(map);
    T = readtable(xlsxPath, opts, "Sheet", sh);

    % Skip empty sheets
    if isempty(T) || height(T) == 0
        continue
    end

    % Standardize variable names and types
    T = renamevars(T, cellstr(map), cellstr(required));

    T.ID = makeNumericColumn(T.ID, "ID", sh);
    T.x  = makeNumericColumn(T.x,  "x",  sh);
    T.y  = makeNumericColumn(T.y,  "y",  sh);

    % Add platten name from sheet name
    T.Platten = repmat(sh, height(T), 1);

    % Reorder columns for consistency
    T = movevars(T, "Platten", "Before", 1);
    % T = T(:, {"Platten","ID","x","y"});

    % Append to global table
    sensorHoles = [sensorHoles; T]; %#ok<AGROW>
end
end

function posesTbl = standardizePlattenPoseTable(posesTbl)
% standardizePlattenPoseTable - Standardize platten mounting table
%
% Required variables after standardization:
%   Platten, Face, Rotation, dx, dy

required = ["Platten","Face","Rotation","dx","dy"];
vnames = string(posesTbl.Properties.VariableNames);

map = strings(size(required));
for k = 1:numel(required)
    hit = find(strcmpi(vnames, required(k)), 1, "first");
    if ~isempty(hit)
        map(k) = vnames(hit);
    end
end

if any(map == "")
    missing = strjoin(required(map == ""), ", ");
    error("platten_locations.xlsx is missing required column(s): %s", missing);
end

posesTbl = renamevars(posesTbl, cellstr(map), cellstr(required));
posesTbl = posesTbl(:, cellstr(required));

posesTbl.Platten  = string(posesTbl.Platten);
posesTbl.Face     = upper(strtrim(string(posesTbl.Face)));
posesTbl.Rotation = makeNumericColumn(posesTbl.Rotation, "Rotation", "platten_locations.xlsx");
posesTbl.dx       = makeNumericColumn(posesTbl.dx,       "dx",       "platten_locations.xlsx");
posesTbl.dy       = makeNumericColumn(posesTbl.dy,       "dy",       "platten_locations.xlsx");

if any(ismissing(posesTbl.Platten) | posesTbl.Platten == "")
    error("Column Platten in platten_locations.xlsx contains empty values.");
end

if any(ismissing(posesTbl.Face) | posesTbl.Face == "")
    error("Column Face in platten_locations.xlsx contains empty values.");
end

if numel(unique(posesTbl.Platten)) ~= height(posesTbl)
    dup = unique(posesTbl.Platten(isDuplicatedString(posesTbl.Platten)));
    error("Each platten must appear only once in platten_locations.xlsx. Duplicates: %s", ...
        strjoin(dup, ", "));
end
end

function sensorsFace = computeFaceCoordinates(sensorsTbl, posesTbl)
% computeFaceCoordinates - Convert platten-local coordinates to face coordinates
%
% Inputs
%   sensorsTbl : table with variables Platten, ID, x, y
%   posesTbl   : table with variables Platten, Face, Rotation, dx, dy
%
% Output
%   sensorsFace : table with variables
%       Platten, ID, Face, x_face, y_face

reqS = ["Platten","ID","x","y"];
reqP = ["Platten","Face","Rotation","dx","dy"];

assert(all(ismember(reqS, string(sensorsTbl.Properties.VariableNames))), ...
    "sensorsTbl must contain variables: %s", strjoin(reqS, ", "));
assert(all(ismember(reqP, string(posesTbl.Properties.VariableNames))), ...
    "posesTbl must contain variables: %s", strjoin(reqP, ", "));

sensorsTbl.Platten = string(sensorsTbl.Platten);
posesTbl.Platten   = string(posesTbl.Platten);
posesTbl.Face      = string(posesTbl.Face);

sensorsTbl.ID = makeNumericColumn(sensorsTbl.ID, "ID", "sensorsTbl");
sensorsTbl.x  = makeNumericColumn(sensorsTbl.x,  "x",  "sensorsTbl");
sensorsTbl.y  = makeNumericColumn(sensorsTbl.y,  "y",  "sensorsTbl");

posesTbl.Rotation = makeNumericColumn(posesTbl.Rotation, "Rotation", "posesTbl");
posesTbl.dx       = makeNumericColumn(posesTbl.dx,       "dx",       "posesTbl");
posesTbl.dy       = makeNumericColumn(posesTbl.dy,       "dy",       "posesTbl");

% Preserve original order
sensorsTbl.rowIdx = (1:height(sensorsTbl)).';

% Merge local sensor positions with platten pose information
joined = innerjoin(sensorsTbl, posesTbl, "Keys", "Platten");

% Warn if some plattens have no pose information
missingPlattens = setdiff(unique(sensorsTbl.Platten), unique(posesTbl.Platten));
if ~isempty(missingPlattens)
    warning("computeFaceCoordinates:MissingPose", ...
        "No pose found for plattens: %s. Their sensors were skipped.", ...
        strjoin(missingPlattens, ", "));
end

% Apply translation then rotation in the complex plane
alpha = deg2rad(joined.Rotation(:));
z     = complex(joined.x(:) + joined.dx(:), joined.y(:) + joined.dy(:));
zr    = z .* exp(1i * alpha);

x_face = real(zr);
y_face = imag(zr);

% Assemble output
sensorsFace = table( ...
    joined.Platten(:), ...
    joined.ID(:), ...
    joined.Face(:), ...
    x_face(:), ...
    y_face(:), ...
    "VariableNames", {"Platten","ID","Face","x_face","y_face"});

% Restore original row order
sensorsFace.rowIdx = joined.rowIdx(:);
sensorsFace = sortrows(sensorsFace, "rowIdx");
sensorsFace.rowIdx = [];
end

function sensorsGlobal = computeGlobalCoordinates(sensorsTbl, posesTbl, L)
% computeGlobalCoordinates - Convert platten-local coordinates to global XYZ
%
% Inputs
%   sensorsTbl : table with variables Platten, ID, x, y
%   posesTbl   : table with variables Platten, Face, Rotation, dx, dy
%   L          : specimen size
%
% Output
%   sensorsGlobal : table with variables
%       Platten, ID, Face, X, Y, Z

reqS = ["Platten","ID","x","y"];
reqP = ["Platten","Face","Rotation","dx","dy"];

assert(all(ismember(reqS, string(sensorsTbl.Properties.VariableNames))), ...
    "sensorsTbl must contain variables: %s", strjoin(reqS, ", "));
assert(all(ismember(reqP, string(posesTbl.Properties.VariableNames))), ...
    "posesTbl must contain variables: %s", strjoin(reqP, ", "));

validateattributes(L, {'numeric'}, {'scalar','real','finite','nonnegative'}, ...
    mfilename, 'L');

sensorsTbl.Platten = string(sensorsTbl.Platten);
posesTbl.Platten   = string(posesTbl.Platten);
posesTbl.Face      = upper(strtrim(string(posesTbl.Face)));

sensorsTbl.ID = makeNumericColumn(sensorsTbl.ID, "ID", "sensorsTbl");
sensorsTbl.x  = makeNumericColumn(sensorsTbl.x,  "x",  "sensorsTbl");
sensorsTbl.y  = makeNumericColumn(sensorsTbl.y,  "y",  "sensorsTbl");

posesTbl.Rotation = makeNumericColumn(posesTbl.Rotation, "Rotation", "posesTbl");
posesTbl.dx       = makeNumericColumn(posesTbl.dx,       "dx",       "posesTbl");
posesTbl.dy       = makeNumericColumn(posesTbl.dy,       "dy",       "posesTbl");

% Preserve original order
sensorsTbl.rowIdx = (1:height(sensorsTbl)).';

% Merge sensor coordinates with platten mounting data
joined = innerjoin(sensorsTbl, posesTbl, "Keys", "Platten");

% Warn for plattens that could not be mapped
missingPlattens = setdiff(unique(sensorsTbl.Platten), unique(posesTbl.Platten));
if ~isempty(missingPlattens)
    warning("computeGlobalCoordinates:MissingPose", ...
        "No pose found for plattens: %s. Their sensors were skipped.", ...
        strjoin(missingPlattens, ", "));
end

% Local platten coordinates -> face coordinates
alpha  = deg2rad(joined.Rotation(:));
z      = complex(joined.x(:) + joined.dx(:), joined.y(:) + joined.dy(:));
zr     = z .* exp(1i * alpha);
x_face = real(zr);
y_face = imag(zr);

% Face coordinates -> global XYZ coordinates
F = upper(joined.Face(:));
n = height(joined);

X = zeros(n,1);
Y = zeros(n,1);
Z = zeros(n,1);

% Face centers
cxN = L/2; cyN = L;   czN = L/2;
cxS = L/2; cyS = 0;   czS = L/2;
cxE = L;   cyE = L/2; czE = L/2;
cxW = 0;   cyW = L/2; czW = L/2;
cxT = L/2; cyT = L/2; czT = L;
cxB = L/2; cyB = L/2; czB = 0;

% North face
idx = F == "N";
X(idx) = cxN - x_face(idx);
Y(idx) = cyN;
Z(idx) = czN + y_face(idx);

% South face
idx = F == "S";
X(idx) = cxS + x_face(idx);
Y(idx) = cyS;
Z(idx) = czS + y_face(idx);

% East face
idx = F == "E";
X(idx) = cxE;
Y(idx) = cyE + x_face(idx);
Z(idx) = czE + y_face(idx);

% West face
idx = F == "W";
X(idx) = cxW;
Y(idx) = cyW - x_face(idx);
Z(idx) = czW + y_face(idx);

% Top face
idx = F == "T";
X(idx) = cxT + x_face(idx);
Y(idx) = cyT + y_face(idx);
Z(idx) = czT;

% Bottom face
idx = F == "B";
X(idx) = cxB - x_face(idx);
Y(idx) = cyB + y_face(idx);
Z(idx) = czB;

% Validate face codes
unknown = ~(F == "N" | F == "S" | F == "E" | F == "W" | F == "T" | F == "B");
if any(unknown)
    bad = unique(F(unknown));
    error("computeGlobalCoordinates:UnknownFace", ...
        "Unknown Face code(s): %s. Expected one of N,S,E,W,T,B.", ...
        strjoin(bad, ", "));
end

% Assemble output and restore original order
sensorsGlobal = table( ...
    joined.Platten(:), ...
    joined.ID(:), ...
    F(:), ...
    X(:), ...
    Y(:), ...
    Z(:), ...
    VariableNames = ["Platten","ID","Face","X","Y","Z"]);

sensorsGlobal.rowIdx = joined.rowIdx(:);
sensorsGlobal = sortrows(sensorsGlobal, "rowIdx");
sensorsGlobal.rowIdx = [];
end

function x = makeNumericColumn(x, varName, sourceName)
% makeNumericColumn - Convert an imported column to a numeric column vector

if iscell(x)
    x = string(x);
end

if ischar(x)
    x = string(cellstr(x));
end

if isstring(x) || iscategorical(x)
    x = str2double(string(x));
end

if ~isnumeric(x)
    error('Variable "%s" in %s could not be converted to numeric.', ...
        varName, sourceName);
end

x = double(x(:));

if any(isnan(x))
    error('Variable "%s" in %s contains non-numeric or missing values.', ...
        varName, sourceName);
end
end

function tf = isDuplicatedString(s)
% isDuplicatedString - True for entries whose value appears more than once

s = string(s(:));
[uniqueVals, ~, groupIdx] = unique(s, "stable");
counts = accumarray(groupIdx, 1);
isDupGroup = counts > 1;
tf = isDupGroup(groupIdx);

% Keep only repeated occurrences information as logical mask over all rows
% (all members of duplicated groups are marked true)
tf = logical(tf(:)); %#ok<NASGU>
tf = counts(groupIdx) > 1;
end

function usedSensors = buildUsedSensorsTable(sensorsGlobal, transducers)
% buildUsedSensorsTable - Match transformed holes to transducer metadata

usedSensors = sensorsGlobal([], :);
usedSensors.channel = zeros(0, 1);

if isempty(transducers) || transducers.n_transducers == 0
    return
end

leftKey = sensorsGlobal.Platten + "_" + string(sensorsGlobal.ID);
rightKey = string(transducers.platten) + "_" + string(transducers.local_id);

[isUsed, loc] = ismember(leftKey, rightKey);
usedSensors = sensorsGlobal(isUsed, :);
usedSensors.channel = double(transducers.channel(loc(isUsed)));
usedSensors = sortrows(usedSensors, "channel");
end

function plotFaceSensorMarkers(sensorsTbl, faceCode, markerColor, markerSize, markerFaceColor, lineWidth)
% plotFaceSensorMarkers - Plot unlabeled hole markers on one specimen face

if isempty(sensorsTbl)
    return
end

faceCode = upper(string(faceCode));
isFace = sensorsTbl.Face == faceCode;

if ~any(isFace)
    return
end

[xFace, yFace] = projectFaceCoordinates(sensorsTbl(isFace, :), faceCode);

hFace = plot(xFace, yFace);
hFace.Marker = "o";
hFace.MarkerSize = markerSize;
hFace.MarkerFaceColor = markerFaceColor;
hFace.MarkerEdgeColor = markerColor;
hFace.LineWidth = lineWidth;
hFace.LineStyle = "none";
end

function plotUsedFaceSensors(sensorsTbl, faceCode, markerColor, markerSize, textShift)
% plotUsedFaceSensors - Plot used sensors on one face with filled markers and labels

if isempty(sensorsTbl)
    return
end

faceCode = upper(string(faceCode));
isFace = sensorsTbl.Face == faceCode;

if ~any(isFace)
    return
end

sensorsFace = sensorsTbl(isFace, :);
[xFace, yFace] = projectFaceCoordinates(sensorsFace, faceCode);

plotFaceSensorMarkers(sensorsFace, faceCode, markerColor, markerSize, markerColor, 1.0);

for iSensor = 1:numel(xFace)
    text(xFace(iSensor) + textShift, yFace(iSensor) + textShift, ...
        num2str(sensorsFace.channel(iSensor)));
end
end

function plotUsedFaceSensors3D(allHoles, usedSensors, faceCode, markerColor, markerSize, ...
        textShift, vertices, blockFaces, xLimits, yLimits, zLimits, sensorDescription)
% plotUsedFaceSensors3D - Show one face's holes and used sensors on the 3D block

faceCode = upper(string(faceCode));
isHoleOnFace = allHoles.Face == faceCode;

figure
hold on

patch("Vertices", vertices, "Faces", blockFaces, ...
    "FaceColor", "k", "FaceAlpha", 0.05, "EdgeColor", "k");

% Draw every hole on the selected face as an open circle.
holesOnFace = allHoles(isHoleOnFace, :);
if ~isempty(holesOnFace)
    hHoles = plot3(holesOnFace.X, holesOnFace.Y, holesOnFace.Z);
    hHoles.Marker = "o";
    hHoles.MarkerSize = markerSize;
    hHoles.MarkerFaceColor = "none";
    hHoles.MarkerEdgeColor = [0.25, 0.25, 0.25];
    hHoles.LineWidth = 0.75;
    hHoles.LineStyle = "none";
end

% Overlay only the used sensors from the selected face as filled circles.
if ~isempty(usedSensors)
    usedOnFace = usedSensors(usedSensors.Face == faceCode, :);
else
    usedOnFace = usedSensors;
end

if ~isempty(usedOnFace)
    hUsed = plot3(usedOnFace.X, usedOnFace.Y, usedOnFace.Z);
    hUsed.Marker = "o";
    hUsed.MarkerSize = markerSize;
    hUsed.MarkerFaceColor = markerColor;
    hUsed.MarkerEdgeColor = markerColor;
    hUsed.LineWidth = 1.0;
    hUsed.LineStyle = "none";

    for iSensor = 1:height(usedOnFace)
        text(usedOnFace.X(iSensor) + textShift, ...
            usedOnFace.Y(iSensor) + textShift, ...
            usedOnFace.Z(iSensor) + textShift, ...
            num2str(usedOnFace.channel(iSensor)));
    end
end

xlim(xLimits)
ylim(yLimits)
zlim(zLimits)
axis equal
grid on
xlabel("Easting")
ylabel("Northing")
zlabel("Top")

switch faceCode
    case "E"
        faceName = "East";
        view(90, 25)
    case "W"
        faceName = "West";
        view(-90, 25)
    case "N"
        faceName = "North";
        view(180, 25)
    case "S"
        faceName = "South";
        view(0, 25)
    case "T"
        faceName = "Top";
        view(-37.5, 30)
    case "B"
        faceName = "Bottom";
        % % View from below and from the West, looking East. Keeping the
        % % camera up-vector vertical makes North increase toward screen-left.
        % view(-90, -30)
        % camup([0, 0, 1])
    otherwise
        error("plotUsedFaceSensors3D:UnknownFace", ...
            "Unknown Face code %s. Expected one of E, W, N, S, T, B.", faceCode);
end

title(sensorDescription + " on " + faceName + " face - 3D view")
end

function [xFace, yFace] = projectFaceCoordinates(sensorsTbl, faceCode)
% projectFaceCoordinates - Convert global XYZ coordinates to face plot axes

faceCode = upper(string(faceCode));

switch faceCode
    case {"E", "W"}
        xFace = sensorsTbl.Y;
        yFace = sensorsTbl.Z;
    case {"N", "S"}
        xFace = sensorsTbl.X;
        yFace = sensorsTbl.Z;
    case {"T", "B"}
        xFace = sensorsTbl.X;
        yFace = sensorsTbl.Y;
    otherwise
        error("projectFaceCoordinates:UnknownFace", ...
            "Unknown Face code %s. Expected one of E, W, N, S, T, B.", faceCode);
end
end

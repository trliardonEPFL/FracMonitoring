%% showVpVsResults.m
% -------------------------------------------------------------------------
% GEL - EPFL - 2026
%
% Plotting results and getting mean, median, etc.
%
% -------------------------------------------------------------------------

%% Initialization
close all
clearvars
clc

scriptPath = matlab.desktop.editor.getActiveFilename;
if isempty(scriptPath)
    scriptPath = mfilename("fullpath");
end
scriptFolder = fileparts(scriptPath);
repoRoot = findParentWithFolders(scriptFolder, "src");
experimentDirectory = findParentWithFolders(scriptFolder, ["Data","Figures","Setup","Scripts"]);

addpath(genpath(fullfile(repoRoot, "src")), '-begin')

rawDataDirectory = fullfile(experimentDirectory, "Data", "Raw");
processedDataDirectory = fullfile(experimentDirectory, "Data", "Processed");
setupDirectory = fullfile(experimentDirectory, "Setup");

%% [USER INPUT]

picked_time_filename = "picked_time_14.mat";
rho = 3000; % Material density (kg/m^3). From 2022 papers. Slightly smaller than Tru-Stone reports

%% Load data

load(fullfile(processedDataDirectory,picked_time_filename))

%% Get velocity

% Distance is stored in mm and arrival time in microseconds. Their ratio is
% km/s, so multiply by 1000 to obtain the SI units required by the elastic
% moduli calculation.
Velocity = 1e3 * pickedTimeTable.Distance ./ pickedTimeTable.ArrivalTime_us;
pickedTimeTable = addvars(pickedTimeTable,Velocity);

%% Plot Vp and Vs

blockNames = ["TC", "TD"];
blockColors = [0.00, 0.45, 0.74;   % TC: blue
               0.85, 0.33, 0.10];  % TD: orange
measurementIndex = (1:height(pickedTimeTable))';

figure("Name", "Vp / Vs results", "Color", "w")
ax = axes();
hold(ax, "on")

for iBlock = 1:numel(blockNames)
    isBlock = string(pickedTimeTable.Block) == blockNames(iBlock);
    plot(ax, measurementIndex(isBlock), pickedTimeTable.Velocity(isBlock), "o", ...
        "Color", blockColors(iBlock,:), ...
        "MarkerFaceColor", blockColors(iBlock,:), ...
        "DisplayName", blockNames(iBlock));
end

xlabel(ax, "Measurement index")
ylabel(ax, "Velocity (m/s)")
title(ax, "Measured velocities by block")
legend(ax, "Location", "best")
grid(ax, "on")
box(ax, "on")

%% Plot velocity by excitation frequency

figure("Name", "Velocity by frequency", "Color", "w")
ax = axes();
hold(ax, "on")

for iBlock = 1:numel(blockNames)
    isBlock = string(pickedTimeTable.Block) == blockNames(iBlock);
    scatter(ax, pickedTimeTable.Frequency(isBlock), pickedTimeTable.Velocity(isBlock), ...
        45, blockColors(iBlock,:), "filled", ...
        "DisplayName", blockNames(iBlock));
end

xlabel(ax, "Frequency")
ylabel(ax, "Velocity (m/s)")
title(ax, "Measured velocities by frequency and block")
legend(ax, "Location", "best")
grid(ax, "on")
box(ax, "on")

%% Plot velocity by propagation axis for each block and wave type

axisNames = ["TB-AD", "TB-BC", "EW", "NS"];
waveNames = ["P", "S"];
axisValues = string(pickedTimeTable.Axis);
[isKnownAxis, axisIndex] = ismember(axisValues, axisNames);
[frequencyLevels, ~, frequencyIndex] = unique(pickedTimeTable.Frequency, "sorted");
frequencyOffsets = linspace(-0.24, 0.24, numel(frequencyLevels));

figure("Name", "Velocity by propagation axis", "Color", "w")
plotLayout = tiledlayout(2, 2, "TileSpacing", "compact", "Padding", "compact");
title(plotLayout, "Frequency increases from left to right within each axis")
axesByWave = gobjects(numel(waveNames), numel(blockNames));

for iWave = 1:numel(waveNames)
    isWave = string(pickedTimeTable.Wave) == waveNames(iWave);

    for iBlock = 1:numel(blockNames)
        ax = nexttile();
        axesByWave(iWave, iBlock) = ax;
        isBlock = string(pickedTimeTable.Block) == blockNames(iBlock);
        isPlotted = isBlock & isWave & isKnownAxis & isfinite(pickedTimeTable.Velocity);

        if any(isPlotted)
            boxchart(ax, axisIndex(isPlotted), pickedTimeTable.Velocity(isPlotted), ...
                "BoxFaceColor", blockColors(iBlock,:), ...
                "BoxFaceAlpha", 0.25, ...
                "LineWidth", 1.25, ...
                "MarkerStyle", "none")
            hold(ax, "on")
            for iFrequency = 1:numel(frequencyLevels)
                isFrequency = isPlotted & frequencyIndex == iFrequency;
                if ~any(isFrequency)
                    continue
                end

                % Low frequencies use a lighter shade; high frequencies use the base block color.
                lightenFactor = 0.55 * (numel(frequencyLevels) - iFrequency) / ...
                    max(1, numel(frequencyLevels) - 1);
                pointColor = blockColors(iBlock,:) + lightenFactor * (1 - blockColors(iBlock,:));
                scatter(ax, axisIndex(isFrequency) + frequencyOffsets(iFrequency), ...
                    pickedTimeTable.Velocity(isFrequency), 32, pointColor, "filled", ...
                    "MarkerEdgeColor", "w", "LineWidth", 0.5)
            end
        end
        xlim(ax, [0.5, numel(axisNames) + 0.5])
        xticks(ax, 1:numel(axisNames))
        xticklabels(ax, axisNames)
        xlabel(ax, "Propagation axis")
        ylabel(ax, "Velocity (m/s)")
        title(ax, blockNames(iBlock) + " - " + waveNames(iWave) + " wave")
        grid(ax, "on")
        box(ax, "on")
    end
end

for iWave = 1:numel(waveNames)
    isWave = string(pickedTimeTable.Wave) == waveNames(iWave);
    velocityValues = pickedTimeTable.Velocity(isWave & isKnownAxis & isfinite(pickedTimeTable.Velocity));
    if isempty(velocityValues)
        continue
    end
    velocityLimits = [min(velocityValues), max(velocityValues)];
    if velocityLimits(1) == velocityLimits(2)
        padding = max(1, 0.05 * abs(velocityLimits(1)));
        velocityLimits = velocityLimits + [-padding, padding];
    end
    for iBlock = 1:numel(blockNames)
        ylim(axesByWave(iWave, iBlock), velocityLimits)
    end
end

%% Print velocity summary by block, axis, and wave type

summaryRows = table();
for iBlock = 1:numel(blockNames)
    isBlock = string(pickedTimeTable.Block) == blockNames(iBlock);

    for iAxis = 1:numel(axisNames)
        isAxis = axisValues == axisNames(iAxis);

        for iWave = 1:numel(waveNames)
            isWave = string(pickedTimeTable.Wave) == waveNames(iWave);
            velocityValues = pickedTimeTable.Velocity(isBlock & isAxis & isWave & ...
                isfinite(pickedTimeTable.Velocity));
            if isempty(velocityValues)
                continue
            end

            meanVelocity = mean(velocityValues);
            standardDeviation = std(velocityValues);
            normal95HalfWidth = 1.96 * standardDeviation;
            summaryRows = [summaryRows; table( ...
                blockNames(iBlock), axisNames(iAxis), waveNames(iWave), numel(velocityValues), ...
                meanVelocity, median(velocityValues), standardDeviation, ...
                meanVelocity - normal95HalfWidth, meanVelocity + normal95HalfWidth, normal95HalfWidth, ...
                'VariableNames', ["Block", "Axis", "Wave", "NumValues", ...
                "MeanVelocity_mps", "MedianVelocity_mps", "StdVelocity_mps", ...
                "Normal95Lower_mps", "Normal95Upper_mps","plus_minus"])]; %#ok<AGROW>
        end
    end
end

disp("Velocity summary by block, propagation axis, and wave type:")
disp(summaryRows)

%% Print velocity summary by block and wave type

blockSummaryRows = table();
for iBlock = 1:numel(blockNames)
    isBlock = string(pickedTimeTable.Block) == blockNames(iBlock);

    for iWave = 1:numel(waveNames)
        isWave = string(pickedTimeTable.Wave) == waveNames(iWave);
        velocityValues = pickedTimeTable.Velocity(isBlock & isWave & ...
            isfinite(pickedTimeTable.Velocity));
        if isempty(velocityValues)
            continue
        end

        meanVelocity = mean(velocityValues);
        standardDeviation = std(velocityValues);
        normal95HalfWidth = 1.96 * standardDeviation;
        blockSummaryRows = [blockSummaryRows; table( ...
            blockNames(iBlock), waveNames(iWave), numel(velocityValues), ...
            meanVelocity, median(velocityValues), standardDeviation, ...
            meanVelocity - normal95HalfWidth, meanVelocity + normal95HalfWidth, normal95HalfWidth, ...
            'VariableNames', ["Block", "Wave", "NumValues", ...
            "MeanVelocity_mps", "MedianVelocity_mps", "StdVelocity_mps", ...
            "Normal95Lower_mps", "Normal95Upper_mps", "plus_minus"])]; %#ok<AGROW>
    end
end

disp("Velocity summary by block and wave type:")
disp(blockSummaryRows)

%% Plot signal strength vs frequency

% Same than Vp Vs
% Upper subplots = Vp, lower = Vs
% Left = TC, Right = TD
meanAbsoluteSignal = mean(abs([pickedTimeTable.SignalMin, pickedTimeTable.SignalMax]), 2, "omitnan");
normalizedMeanAbsoluteSignal = nan(height(pickedTimeTable), 1);

for iBlock = 1:numel(blockNames)
    isBlock = string(pickedTimeTable.Block) == blockNames(iBlock);

    for iAxis = 1:numel(axisNames)
        isAxis = axisValues == axisNames(iAxis);

        for iWave = 1:numel(waveNames)
            isWave = string(pickedTimeTable.Wave) == waveNames(iWave);
            isGroup = isBlock & isAxis & isWave;
            if ~any(isGroup)
                continue
            end
            groupMaximum = max(meanAbsoluteSignal(isGroup), [], "omitnan");

            if isfinite(groupMaximum) && groupMaximum > 0
                normalizedMeanAbsoluteSignal(isGroup) = ...
                    meanAbsoluteSignal(isGroup) / groupMaximum;
            end
        end
    end
end

signalStrengthTable = pickedTimeTable(:, ["Block", "Axis", "Wave", "Frequency", "SignalMin", "SignalMax"]);
signalStrengthTable.MeanAbsoluteSignal = meanAbsoluteSignal;
signalStrengthTable.NormalizedMeanAbsoluteSignal = normalizedMeanAbsoluteSignal;
signalStrengthTable = sortrows(signalStrengthTable, ["Block", "Axis", "Wave", "Frequency"]);

disp("Normalized signal amplitude by block, axis, wave type, and frequency:")
disp(signalStrengthTable)

figure("Name", "Normalized signal strength by frequency", "Color", "w")
signalLayout = tiledlayout(2, 2, "TileSpacing", "compact", "Padding", "compact");
title(signalLayout, "Normalized signal strength by excitation frequency")
axisColors = nebula(numel(axisNames));

for iWave = 1:numel(waveNames)
    isWave = string(pickedTimeTable.Wave) == waveNames(iWave);

    for iBlock = 1:numel(blockNames)
        ax = nexttile();
        isBlock = string(pickedTimeTable.Block) == blockNames(iBlock);
        lineHandles = gobjects(numel(axisNames), 1);
        hold(ax, "on")

        for iAxis = 1:numel(axisNames)
            isAxis = axisValues == axisNames(iAxis);
            isPlotted = isBlock & isWave & isAxis & isfinite(normalizedMeanAbsoluteSignal);
            if ~any(isPlotted)
                continue
            end

            [frequencies, order] = sort(pickedTimeTable.Frequency(isPlotted));
            normalizedSignal = normalizedMeanAbsoluteSignal(isPlotted);
            lineHandles(iAxis) = plot(ax, frequencies, normalizedSignal(order), "-o", ...
                "Color", axisColors(iAxis,:), ...
                "MarkerFaceColor", axisColors(iAxis,:), ...
                "LineWidth", 1.25, ...
                "DisplayName", axisNames(iAxis));
        end

        xlabel(ax, "Excitation frequency")
        if iBlock == 1
            ylabel(ax, "Normalized signal strength")
            % ylabel(ax, ...
            %     "$\frac{\left(|S_{\min}|+|S_{\max}|\right)/2}{\max_f\left[\left(|S_{\min}|+|S_{\max}|\right)/2\right]}$", ...
            %     "Interpreter", "latex")
        else
            ylabel(ax, "")
        end
        title(ax, blockNames(iBlock) + " - " + waveNames(iWave) + " wave")
        ylim(ax, [0, 1.05])
        grid(ax, "on")
        box(ax, "on")

        if iWave == 1 && iBlock == numel(blockNames)
            validHandles = lineHandles(isgraphics(lineHandles));
            legend(ax, validHandles, "Location", "best")
        end
    end
end

%% Compute elastic properties from paired Vp and Vs measurements

% Average repeated picks before pairing P and S waves acquired for the same
% block, propagation axis, and excitation frequency.
pairingVariables = ["Block", "Axis", "Frequency"];
isPWave = string(pickedTimeTable.Wave) == "P" & isfinite(pickedTimeTable.Velocity);
isSWave = string(pickedTimeTable.Wave) == "S" & isfinite(pickedTimeTable.Velocity);

vpTable = groupsummary(pickedTimeTable(isPWave, :), pairingVariables, "mean", "Velocity");
vsTable = groupsummary(pickedTimeTable(isSWave, :), pairingVariables, "mean", "Velocity");
vpTable = renamevars(vpTable(:, [pairingVariables, "mean_Velocity"]), "mean_Velocity", "Vp");
vsTable = renamevars(vsTable(:, [pairingVariables, "mean_Velocity"]), "mean_Velocity", "Vs");

elasticPropertiesTable = innerjoin(vpTable, vsTable, "Keys", pairingVariables);
[youngModulus, shearModulus, poissonRatio] = getElasticModuli( ...
    rho, elasticPropertiesTable.Vp, elasticPropertiesTable.Vs);
elasticPropertiesTable.YoungModulus_GPa = youngModulus / 1e9;
elasticPropertiesTable.ShearModulus_GPa = shearModulus / 1e9;
elasticPropertiesTable.PoissonRatio = poissonRatio;
elasticPropertiesTable = sortrows(elasticPropertiesTable, pairingVariables);

disp("Elastic properties by block, propagation axis, and frequency:")
disp(elasticPropertiesTable)

%% Plot Young's modulus and Poisson's ratio

elasticMeasurementIndex = (1:height(elasticPropertiesTable))';
propertyNames = ["YoungModulus_GPa", "PoissonRatio"];
propertyLabels = ["Young's modulus (GPa)", "Poisson's ratio"];
propertyTitles = ["Young's modulus", "Poisson's ratio"];

figure("Name", "Elastic property results", "Color", "w")
elasticLayout = tiledlayout(2, 1, "TileSpacing", "compact", "Padding", "compact");

for iProperty = 1:numel(propertyNames)
    ax = nexttile(elasticLayout);
    hold(ax, "on")
    propertyValues = elasticPropertiesTable.(propertyNames(iProperty));

    for iBlock = 1:numel(blockNames)
        isBlock = string(elasticPropertiesTable.Block) == blockNames(iBlock);
        plot(ax, elasticMeasurementIndex(isBlock), propertyValues(isBlock), "o", ...
            "Color", blockColors(iBlock,:), ...
            "MarkerFaceColor", blockColors(iBlock,:), ...
            "DisplayName", blockNames(iBlock));
    end

    xlabel(ax, "Paired measurement index")
    ylabel(ax, propertyLabels(iProperty))
    title(ax, propertyTitles(iProperty) + " by block")
    grid(ax, "on")
    box(ax, "on")
    if iProperty == 1
        legend(ax, "Location", "best")
    end
end

%% Plot elastic properties by excitation frequency

figure("Name", "Elastic properties by frequency", "Color", "w")
frequencyLayout = tiledlayout(2, 1, "TileSpacing", "compact", "Padding", "compact");

for iProperty = 1:numel(propertyNames)
    ax = nexttile(frequencyLayout);
    hold(ax, "on")
    propertyValues = elasticPropertiesTable.(propertyNames(iProperty));

    for iBlock = 1:numel(blockNames)
        isBlock = string(elasticPropertiesTable.Block) == blockNames(iBlock);
        scatter(ax, elasticPropertiesTable.Frequency(isBlock), propertyValues(isBlock), ...
            45, blockColors(iBlock,:), "filled", "DisplayName", blockNames(iBlock));
    end

    xlabel(ax, "Frequency")
    ylabel(ax, propertyLabels(iProperty))
    title(ax, propertyTitles(iProperty) + " by frequency and block")
    grid(ax, "on")
    box(ax, "on")
    if iProperty == 1
        legend(ax, "Location", "best")
    end
end

%% Plot elastic properties by propagation axis for each block

axisPropertyNames = ["YoungModulus_GPa", "PoissonRatio", "ShearModulus_GPa"];
axisPropertyLabels = ["Young's modulus (GPa)", "Poisson's ratio", "Shear modulus (GPa)"];
axisPropertyTitles = ["Young's modulus", "Poisson's ratio", "Shear modulus"];

elasticAxisValues = string(elasticPropertiesTable.Axis);
[isKnownElasticAxis, elasticAxisIndex] = ismember(elasticAxisValues, axisNames);
[elasticFrequencyLevels, ~, elasticFrequencyIndex] = unique( ...
    elasticPropertiesTable.Frequency, "sorted");
elasticFrequencyOffsets = linspace(-0.24, 0.24, numel(elasticFrequencyLevels));

figure("Name", "Elastic properties by propagation axis", "Color", "w")
propertyLayout = tiledlayout(3, 2, "TileSpacing", "compact", "Padding", "compact");
title(propertyLayout, "Frequency increases from left to right within each axis")
axesByProperty = gobjects(numel(axisPropertyNames), numel(blockNames));

for iProperty = 1:numel(axisPropertyNames)
    propertyValues = elasticPropertiesTable.(axisPropertyNames(iProperty));

    for iBlock = 1:numel(blockNames)
        ax = nexttile(propertyLayout);
        axesByProperty(iProperty, iBlock) = ax;
        isBlock = string(elasticPropertiesTable.Block) == blockNames(iBlock);
        isPlotted = isBlock & isKnownElasticAxis & isfinite(propertyValues);

        if any(isPlotted)
            boxchart(ax, elasticAxisIndex(isPlotted), propertyValues(isPlotted), ...
                "BoxFaceColor", blockColors(iBlock,:), ...
                "BoxFaceAlpha", 0.25, ...
                "LineWidth", 1.25, ...
                "MarkerStyle", "none")
            hold(ax, "on")

            for iFrequency = 1:numel(elasticFrequencyLevels)
                isFrequency = isPlotted & elasticFrequencyIndex == iFrequency;
                if ~any(isFrequency)
                    continue
                end

                lightenFactor = 0.55 * (numel(elasticFrequencyLevels) - iFrequency) / ...
                    max(1, numel(elasticFrequencyLevels) - 1);
                pointColor = blockColors(iBlock,:) + ...
                    lightenFactor * (1 - blockColors(iBlock,:));
                scatter(ax, elasticAxisIndex(isFrequency) + elasticFrequencyOffsets(iFrequency), ...
                    propertyValues(isFrequency), 32, pointColor, "filled", ...
                    "MarkerEdgeColor", "w", "LineWidth", 0.5)
            end
        end

        xlim(ax, [0.5, numel(axisNames) + 0.5])
        xticks(ax, 1:numel(axisNames))
        xticklabels(ax, axisNames)
        xlabel(ax, "Propagation axis")
        ylabel(ax, axisPropertyLabels(iProperty))
        title(ax, blockNames(iBlock) + " - " + axisPropertyTitles(iProperty))
        grid(ax, "on")
        box(ax, "on")
    end

    finiteValues = propertyValues(isKnownElasticAxis & isfinite(propertyValues));
    if ~isempty(finiteValues)
        propertyLimits = [min(finiteValues), max(finiteValues)];
        if propertyLimits(1) == propertyLimits(2)
            padding = max(0.01, 0.05 * abs(propertyLimits(1)));
            propertyLimits = propertyLimits + [-padding, padding];
        end
        for iBlock = 1:numel(blockNames)
            ylim(axesByProperty(iProperty, iBlock), propertyLimits)
        end
    end
end

%% Print elastic property summary by block and propagation axis

summaryPropertyNames = ["YoungModulus_GPa", "PoissonRatio", "ShearModulus_GPa"];
summaryPropertyLabels = ["YoungModulus", "PoissonRatio", "ShearModulus"];
summaryPropertyUnits = ["GPa", "-", "GPa"];

elasticSummaryRows = table();
for iBlock = 1:numel(blockNames)
    isBlock = string(elasticPropertiesTable.Block) == blockNames(iBlock);

    for iAxis = 1:numel(axisNames)
        isAxis = elasticAxisValues == axisNames(iAxis);

        for iProperty = 1:numel(summaryPropertyNames)
            propertyValues = elasticPropertiesTable.(summaryPropertyNames(iProperty));
            values = propertyValues(isBlock & isAxis & isfinite(propertyValues));
            if isempty(values)
                continue
            end

            meanValue = mean(values);
            standardDeviation = std(values);
            normal95HalfWidth = 1.96 * standardDeviation;
            elasticSummaryRows = [elasticSummaryRows; table( ...
                blockNames(iBlock), axisNames(iAxis), summaryPropertyLabels(iProperty), ...
                summaryPropertyUnits(iProperty), numel(values), meanValue, median(values), ...
                standardDeviation, meanValue - normal95HalfWidth, ...
                meanValue + normal95HalfWidth, normal95HalfWidth, ...
                'VariableNames', ["Block", "Axis", "Property", "Unit", "NumValues", ...
                "Mean", "Median", "Std", "Normal95Lower", "Normal95Upper", ...
                "plus_minus"])]; %#ok<AGROW>
        end
    end
end

disp("Elastic property summary by block and propagation axis:")
disp(elasticSummaryRows)

%% Print elastic property summary by block

elasticBlockSummaryRows = table();
for iBlock = 1:numel(blockNames)
    isBlock = string(elasticPropertiesTable.Block) == blockNames(iBlock);

    for iProperty = 1:numel(summaryPropertyNames)
        propertyValues = elasticPropertiesTable.(summaryPropertyNames(iProperty));
        values = propertyValues(isBlock & isfinite(propertyValues));
        if isempty(values)
            continue
        end

        meanValue = mean(values);
        standardDeviation = std(values);
        normal95HalfWidth = 1.96 * standardDeviation;
        elasticBlockSummaryRows = [elasticBlockSummaryRows; table( ...
            blockNames(iBlock), summaryPropertyLabels(iProperty), ...
            summaryPropertyUnits(iProperty), numel(values), meanValue, median(values), ...
            standardDeviation, meanValue - normal95HalfWidth, ...
            meanValue + normal95HalfWidth, normal95HalfWidth, ...
            'VariableNames', ["Block", "Property", "Unit", "NumValues", ...
            "Mean", "Median", "Std", "Normal95Lower", "Normal95Upper", ...
            "plus_minus"])]; %#ok<AGROW>
    end
end

disp("Elastic property summary by block:")
disp(elasticBlockSummaryRows)

%% Functions

function parentDir = findParentWithFolders(startDir, requiredFolderNames)
requiredFolderNames = string(requiredFolderNames(:));
currentDir = string(startDir);
while true
    if all(arrayfun(@(folderName) isfolder(fullfile(currentDir, folderName)), requiredFolderNames))
        parentDir = char(currentDir);
        return
    end
    nextDir = string(fileparts(currentDir));
    if nextDir == currentDir
        error("Could not find a parent directory containing: %s", strjoin(requiredFolderNames, ", "))
    end
    currentDir = nextDir;
end
end


function [E, G, nu] = getElasticModuli(rho,Vp,Vs)

G = rho * Vs.^2;
nu = 0.5 * (Vp.^2 - 2*Vs.^2) ./ (Vp.^2 - Vs.^2);
E = 2 * G .* (1 + nu);

end

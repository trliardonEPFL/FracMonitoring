function createPlattenPositions(plattenIDs, directory)
%
%   GEL - EPFL - 2025 | Tristan Liardon
%
%   This function generates and saves the 2D coordinates of the sensor positions
%   (in meters) for each platten specified in `plattenIDs`. The coordinates are
%   written as CSV files into the specified `directory`. Each file is named
%   according to the platten ID (e.g., "A.csv").
%
%   The positions are predefined:
%     - Plattens A and B: circular arrangement with cross and diagonal spacing
%     - Plattens C, D, E, F: rectangular grid with symmetric spacing
%
%   INPUTS:
%     plattenIDs : Cell array of platten ID strings (e.g., {"A", "D", "F"})
%     directory  : Output directory path for saving CSV files

for iplatten = 1:length(plattenIDs)

    currentPlatten = plattenIDs{iplatten};

    % Create output path for CSV file
    filepath = fullfile(directory, currentPlatten + ".csv");

    switch currentPlatten

        case {'A','B'}
            % ---- Plattens A and B: cross and diagonal configuration ----

            % Spacing constants (in meters)
            dcross = 18e-3;    % spacing for cross configuration
            ddiag1 = 34e-3;    % first diagonal spacing
            ddiag2 = 28e-3;    % additional diagonal spacing

            % Define x positions: 10 zeros, cross positions, and diagonals
            x_tmp = [zeros(1,10), [5 4 3 2 1]*dcross, ...
                -[1 2 3 4 5]*dcross, ...
                [-(ddiag1+2*ddiag2), -(ddiag1+diag2), -ddiag1, ddiag1, ...
                ddiag1+ddiag2, ddiag1+2*ddiag2, ...
                -(ddiag1+2*ddiag2), -(ddiag1+diag2), -ddiag1, ddiag1, ...
                ddiag1+ddiag2, ddiag1+2*ddiag2]/sqrt(2)]';

            % Define y positions: cross and diagonal positions
            y_tmp = [[5 4 3 2 1]*dcross, -[1 2 3 4 5]*dcross, ...
                zeros(1,10), ...
                [(ddiag1+2*ddiag2), (ddiag1+ddiag2), ddiag1, ddiag1, ...
                ddiag1+ddiag2, ddiag1+2*ddiag2, ...
                -(ddiag1+2*ddiag2), -(ddiag1+ddiag2), -ddiag1, -ddiag1, ...
                -(ddiag1+ddiag2), -(ddiag1+2*ddiag2)]/sqrt(2)]';

            % Write to CSV
            writematrix([x_tmp, y_tmp], filepath, 'Delimiter', 'comma');

        case {'C','D','E','F'}
            % ---- Plattens C to F: grid layout ----

            % Spacing constants (in meters)
            dhoriz = 50e-3;    % horizontal spacing
            dvert1 = 20e-3;    % inner vertical spacing
            dvert2 = 30e-3;    % outer vertical spacing

            % Define x positions: repeated horizontal positions
            x_tmp = repmat([-dhoriz 0 dhoriz], 1, 4)';

            % Define y positions: four vertical levels
            y_tmp = [ones(1,3)*(dvert1+dvert2), ones(1,3)*dvert1, ...
                ones(1,3)*-dvert1, ones(1,3)*-(dvert1+dvert2)]';

            % Write to CSV
            writematrix([x_tmp, y_tmp], filepath, 'Delimiter', 'comma');

            % NS 160
        case {'K','L'}
            % ORIGIN TO BE DEFINED

            x_tmp = [75, 100, 175, 200];
            y_tmp = [120, 115, 120, 115];

            % NS 90
        case {'G', 'H'}
            % ORIGIN TO BE DEFINED

            x_tmp = [50, 75, 150, 175];
            y_tmp = [205, 200, 205, 200];

            % EW 160
        case {'M','N'}
            % ORIGIN TO BE DEFINED

            x_tmp = [50, 75, 175];
            y_tmp = [115, 120, 120];


            % EW 90
        case {'I','J'}
            % ORIGIN TO BE DEFINED

            x_tmp = [75, 175, 200];
            y_tmp = [200, 200, 205];

    end
end

end
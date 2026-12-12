[selectedFiles, data_folder] = uigetfile( ...
    fullfile("data/", "*.bp"), ...
    "Select converted experimental datasets", ...
    "MultiSelect", "off");
if isequal(selectedFiles, 0)
    return
end
data_folder = string(data_folder);

[~, filename, ~] = fileparts(selectedFiles);

ornot.LoadLibraries();

lateral_extent = 50e-3 * [-1, 1];
axial_extent   = 1e-3  * [20, 100];
resolution     = [512, 512];

bp_filename = fullfile(data_folder, sprintf("%s.bp", filename));
bp = ornot.BeamformParameters.FromFile(bp_filename);

frame_number = 0;
data_filename = fullfile(data_folder, sprintf("%s_%02d.zst", filename, frame_number));

if isempty(bp.data)
    bp = ornot.DataFromFile(bp, data_filename);
end

settings = ornot.BeamformSettings;
settings.regions = ornot.Region.CreateXZPlane(resolution, lateral_extent, axial_extent);
settings.interpolation_mode = OGLBeamformerInterpolationMode.Cubic;
settings.receive_fnumber = 0;
settings.coherency_weighting = false;
settings.decimation_rate = 1;

imageCells = ornot.beamform(bp, settings);

%% Intensity Transform Image
for i = 1:numel(imageCells)
    image = squeeze(imageCells{i})';
    image = image/max(abs(image), [], "all");
    image = 20*log10(abs(image));

    % Display the beamformed image
    figure;
    imagesc(1e3 * linspace(lateral_extent(1), lateral_extent(2), size(image, 2)), 1e3 * linspace(axial_extent(1), axial_extent(2), size(image, 1)), image);
    axis equal;
    colorbar;
    colormap("gray");
    clim([-60, 0]);
    title('Beamformed Image');
    xlabel('X Position (mm)');
    ylabel('Z Position (mm)');
end
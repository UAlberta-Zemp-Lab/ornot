function LoadLibraries(reload, debug)
arguments
    reload(1,1) logical = false
    debug(1,1) logical = false
end

ornotFolderPath = fileparts(mfilename("fullpath"));
addpath(fullfile(ornotFolderPath, "../"));
addpath(fullfile(ornotFolderPath, "../../out/"));
addpath(fullfile(ornotFolderPath, "../../submodules/ogl_beamforming/out/"));
addpath(fullfile(ornotFolderPath, "../../submodules/ogl_beamforming/out/matlab"));
% NOTE: these warnings do not provide useful information and are not at
% all relevant to the functioning of the library.
warning('off','MATLAB:structOnObject');
if reload
    if (libisloaded('ogl_beamformer_lib'))
        if debug, fprintf("Unloading Ogl Beamformer Library\n"); end
        unloadlibrary('ogl_beamformer_lib');
    end
    if (libisloaded('ornot'))
        if debug, fprintf("Unloading ornot Library\n"); end
        unloadlibrary('ornot');
    end
end
if (~libisloaded('ogl_beamformer_lib'))
    [~, ~] = loadlibrary('ogl_beamformer_lib', 'ogl_beamformer_lib_matlab.h');
    api = calllib('ogl_beamformer_lib', 'beamformer_get_api_version');
    fprintf("Loading Ogl Beamformer Library Version %d \n", api);
    calllib('ogl_beamformer_lib', 'beamformer_set_global_timeout', 1000);
    % TODO: attempt to open the shared memory region,
    % and if it fails reload the library and try again
end
if (~libisloaded('ornot'))
    [~, ~] = loadlibrary('ornot', 'ornot.h');
end
end
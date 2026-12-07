-- BenKen Export Selected V7: exports only the selected top-level tracks.
-- Keep this file in the same folder as BenKen_Export_V7.lua.
local script=({reaper.get_action_context()})[2]
local folder=script:match('^(.*)[/\\]') or '.'
BENKEN_EXPORT_TEST=true
local ok,M=pcall(dofile,folder..'/BenKen_Export_V7.lua')
BENKEN_EXPORT_TEST=nil
if not ok then reaper.ShowMessageBox('Could not load BenKen_Export_V7.lua from:\n'..folder..'\n\n'..tostring(M),'BenKen export V7',0) return end
M.run({selectedOnly=true})

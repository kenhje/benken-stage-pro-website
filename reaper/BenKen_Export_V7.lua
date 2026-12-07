-- BenKen Export V7 (7 December 2026)
-- Exports up to 16 top-level tracks (folders welcome) of a REAPER song project to one .benken file.
-- Name the tracks as you like; child tracks are rendered with their folder.
-- BenKen_Export_Selected_V7.lua uses the same code for partial updates.
--
-- New in V7:
--  * Up to 16 top-level tracks with your own names, instead of the six fixed template buses.
--  * Empty top-level tracks (no items, no children) are skipped.
-- Requires REAPER 7.x. No SWS, Python or other extension is required.
--
-- New in V6:
--  * The song end is found automatically from the last region (or the project length when there are no regions).
--    No End-in-seconds field any more.
--  * BPM and time signature are read from REAPER's tempo map: the starting BPM and meter, every tempo and
--    meter change, and the BPM/meter at the start of each region.
--  * "Audio YES/NO": NO exports regions, tempo and time signatures only (no stems), for songs used
--    without audio or to update tempo without re-rendering. Existing audio in BenKen is kept.
--  * The multitrack stem export is unchanged.
local M = {}
local EXPORTER_VERSION = 7
local MAX_BUSES = 16
-- Stems enabled (bit 1) + omit master (bit 2): 3, not 2 on its own.
local STEM_SOURCE = 1 | 2
local RENDER_ACTION = 42230 -- Render using current settings; auto-close dialog.
local function array(t) return setmetatable(t or {}, {__json_array=true}) end
local function quote(s)
  return '"'..tostring(s):gsub('[%z\1-\31\\"]', function(c)
    local escapes={['"']='\\"',['\\']='\\\\',['\n']='\\n',['\r']='\\r',['\t']='\\t'}
    return escapes[c] or string.format('\\u%04x',string.byte(c))
  end)..'"'
end
local function json(value)
  local kind=type(value)
  if kind=='string' then return quote(value) end
  if kind=='number' then assert(value==value and math.abs(value)<math.huge,'Non-finite export value'); return string.format('%.15g',value) end
  if kind=='boolean' then return value and 'true' or 'false' end
  if kind=='nil' then return 'null' end
  assert(kind=='table','Unsupported export value')
  local out={}
  if getmetatable(value) and getmetatable(value).__json_array then
    for i=1,#value do out[#out+1]=json(value[i]) end
    return '['..table.concat(out,',')..']'
  end
  local keys={};for key in pairs(value) do keys[#keys+1]=key end;table.sort(keys)
  for _,key in ipairs(keys) do out[#out+1]=quote(key)..':'..json(value[key]) end
  return '{'..table.concat(out,',')..'}'
end
local function guid(value) return tostring(value):gsub('[{}]',''):lower() end
local function check(ok,message) if not ok then error(message,0) end end
local function rendered_files(directory)
  local files=array();reaper.EnumerateFiles(directory,-1)
  for i=0,1023 do
    local name=reaper.EnumerateFiles(directory,i);if not name then return files end
    check(name~='' and name~='.' and name~='..' and not name:find('[/\\%z\r\n]'),'REAPER returned an invalid rendered filename.')
    files[#files+1]={name=name,path=directory..'/'..name}
  end
  error('Too many files appeared in the temporary render folder.',0)
end
local function select_audio(files,format,bus)
  local audio={}
  for _,file in ipairs(files) do
    if file.name:lower():match('%.mp3$') or file.name:lower():match('%.wav$') then audio[#audio+1]=file end
  end
  check(#audio==1,'Expected one audio file for '..bus..', but REAPER wrote '..#audio..'. See the V7 diagnostic log.')
  check(audio[1].name:lower():sub(-4)==(format=='MP3' and '.mp3' or '.wav'),'REAPER wrote the wrong audio format for '..bus..'.')
  return audio[1].path
end
local function bus_key(value) return tostring(value):match('^%s*(.-)%s*$'):lower() end
local function export_buses(selected_only)
  local all,names={},{}
  for i=0,reaper.CountTracks(0)-1 do
    local track=reaper.GetTrack(0,i)
    if not reaper.GetParentTrack(track) then
      local folder=reaper.GetMediaTrackInfo_Value(track,'I_FOLDERDEPTH')==1
      if folder or reaper.CountTrackMediaItems(track)>0 then
        local _,name=reaper.GetTrackName(track);local key=bus_key(name)
        check(key~='' and not key:match('^track %d+$'),'Give every top-level track a name (Track '..(i+1)..' has none).')
        check(not names[key],'Two top-level tracks are both named '..name..'. Give each one its own name.')
        names[key]=true;all[#all+1]=track
      end
    end
  end
  check(#all>0,'No top-level tracks with audio were found. Put your tracks (or folders) at the top level.')
  check(#all<=MAX_BUSES,'BenKen exports up to '..MAX_BUSES..' top-level tracks, and this project has '..#all..'. Group the rest inside folder tracks.')
  local result={}
  for _,track in ipairs(all) do if not selected_only or reaper.IsTrackSelected(track) then result[#result+1]=track end end
  check(#result>0,'Select one or more top-level tracks for a partial update. Child tracks are exported with their folder.')
  return result
end
local function color(value)
  if not value or value==0 then return nil end
  local r,g,b=reaper.ColorFromNative(value)
  return string.format('#%02x%02x%02x',r,g,b)
end
local function safe_name(value)
  return (value:gsub('[<>:"/\\|?*%z\1-\31]','_'):gsub('^%s+',''):gsub('%s+$',''))
end
local function shell_quote(value) return "'"..value:gsub("'","'\\''").."'" end
local function apple_quote(value)
  return '"'..value:gsub('\\','\\\\'):gsub('"','\\"'):gsub('\r','\\r'):gsub('\n','\\n')..'"'
end
local function choose_output(title,project_file)
  local _,previous=reaper.GetProjExtState(0,'BenKenExport','folder')
  local folder=previous~='' and previous or (project_file:match('^(.*)/') or reaper.GetProjectPath(''))
  local filename=safe_name(title)..'.benken';local accepted,path
  if reaper.JS_Dialog_BrowseForSaveFile then
    local code;code,path=reaper.JS_Dialog_BrowseForSaveFile('Save BenKen project — Export V7',folder,filename,'BenKen project (*.benken)\0*.benken\0\0')
    check(code>=0,'The Save dialog could not be opened.');accepted=code>0
  elseif reaper.GetOS and (reaper.GetOS():find('OSX',1,true) or reaper.GetOS():find('macOS',1,true)) then
    -- Standard macOS Save dialog, without requiring an extra REAPER extension.
    local script='set startFolder to path to desktop folder\ntry\nset startFolder to (POSIX file '..apple_quote(folder)..') as alias\nend try\ntry\nset chosenFile to choose file name with prompt "Save BenKen project — Export V7" default name '..apple_quote(filename)..' default location startFolder\nreturn "BENKEN_SAVE:" & (POSIX path of chosenFile)\non error number -128\nreturn "BENKEN_CANCEL"\nend try'
    local pipe,reason=io.popen('/usr/bin/osascript -e '..shell_quote(script)..' 2>&1','r')
    check(pipe~=nil,'The macOS Save dialog could not be opened: '..tostring(reason))
    local output=pipe:read('a') or '';local closed=pipe:close();output=output:gsub('[\r\n]+$','')
    if output=='BENKEN_CANCEL' then return nil end
    check(closed and output:sub(1,12)=='BENKEN_SAVE:','The macOS Save dialog failed: '..output:sub(1,400))
    accepted=true;path=output:sub(13)
  else
    accepted,path=reaper.GetUserInputs('Save BenKen project — Export V7',1,'Full .benken file path:',folder..'/'..filename)
  end
  if not accepted then return nil end
  check(type(path)=='string' and path~='' and not path:find('[%z\r\n;]'),'Choose a valid .benken path without semicolons.')
  check(path:sub(-1)~='/' and path:sub(-1)~='\\','Choose a filename as well as a folder.')
  if path:sub(-7):lower()~='.benken' then path=path..'.benken' end
  local directory,name=path:match('^(.*)[/\\]([^/\\]+)$')
  if directory=='' and path:sub(1,1)=='/' then directory='/' end
  check(directory and directory~='' and name and name~='.benken','Choose a complete filename in an existing folder.')
  check(path:sub(1,1)=='/' or path:match('^%a:[/\\]'),'Choose an absolute file path.')
  return path,directory
end
local function check_writable(directory,revision)
  local path=directory..'/.BenKen-write-'..revision..'.tmp'
  local probe,reason=io.open(path,'wb')
  check(probe~=nil,'The selected folder is not writable:\n'..directory..'\n'..tostring(reason)..'\nRun Export V7 again and choose another folder.')
  local closed,why=probe:close();os.remove(path);check(closed,'Could not close the write test: '..tostring(why))
end
local numeric_settings={'RENDER_SETTINGS','RENDER_BOUNDSFLAG','RENDER_STARTPOS','RENDER_ENDPOS','RENDER_CHANNELS','RENDER_SRATE','RENDER_TAILFLAG','RENDER_ADDTOPROJ','RENDER_NORMALIZE'}
local string_settings={'RENDER_FILE','RENDER_PATTERN','RENDER_FORMAT','RENDER_FORMAT2'}
local function snapshot()
  local saved={numeric={},strings={},selected={},mute={},solo={}}
  for _,key in ipairs(numeric_settings) do saved.numeric[key]=reaper.GetSetProjectInfo(0,key,0,false) end
  for _,key in ipairs(string_settings) do local _,v=reaper.GetSetProjectInfo_String(0,key,'',false);saved.strings[key]=v end
  for i=0,reaper.CountTracks(0)-1 do local track=reaper.GetTrack(0,i);saved.selected[track]=reaper.IsTrackSelected(track);saved.mute[track]=reaper.GetMediaTrackInfo_Value(track,'B_MUTE');saved.solo[track]=reaper.GetMediaTrackInfo_Value(track,'I_SOLO') end
  return saved
end
local function restore(saved)
  for key,value in pairs(saved.numeric) do reaper.GetSetProjectInfo(0,key,value,true) end
  for key,value in pairs(saved.strings) do reaper.GetSetProjectInfo_String(0,key,value,true) end
  for track,value in pairs(saved.selected) do reaper.SetTrackSelected(track,value);reaper.SetMediaTrackInfo_Value(track,'B_MUTE',saved.mute[track]);reaper.SetMediaTrackInfo_Value(track,'I_SOLO',saved.solo[track]) end
  reaper.TrackList_AdjustWindows(false);reaper.UpdateArrange()
end
-- Effective time signature at a time. REAPER markers may leave the meter unset (0 or -1);
-- TimeMap_GetTimeSigAtTime always returns the meter that is really in force.
local function meter_at(time)
  local numerator,denominator=4,4
  if reaper.TimeMap_GetTimeSigAtTime then
    local n,d=reaper.TimeMap_GetTimeSigAtTime(0,time)
    if n and n>0 then numerator=math.floor(n+.5) end
    if d and d>0 then denominator=math.floor(d+.5) end
  end
  return numerator,denominator
end
local function bpm_at(time)
  -- Divided BPM = beats per minute in the meter's own beat unit (quarter in 4/4, eighth in 6/8).
  return reaper.TimeMap_GetDividedBpmAtTime(time)
end
local function regions(duration)
  local result=array();local _,markers,count=reaper.CountProjectMarkers(0)
  for i=0,markers+count-1 do
    local ok,is_region,start,finish,name,index,tint=reaper.EnumProjectMarkers3(0,i)
    if ok and ok~=0 and is_region then
      check(start>=0 and finish>start and finish<=duration+.001,'Regions must lie within this song, starting at or after zero.')
      local n,d=meter_at(start+.0000001)
      result[#result+1]={id='region-'..index,name=name~='' and name or 'Region '..index,start=start,['end']=finish,color=color(tint),bpm=bpm_at(start+.0000001),numerator=n,denominator=d}
    end
  end
  table.sort(result,function(a,b)return a.start<b.start end)
  for i=2,#result do check(result[i].start>=result[i-1]['end']-.001,'Use non-overlapping section regions in this single-song project.') end
  return result
end
local function tempo_map(duration)
  local result=array()
  local n0,d0=meter_at(0)
  result[1]={time=0,bpm=bpm_at(0),numerator=n0,denominator=d0,linear=false}
  for i=0,reaper.CountTempoTimeSigMarkers(0)-1 do
    local ok,time,_,_,_,_,_,linear=reaper.GetTempoTimeSigMarker(0,i)
    if ok and time>=0 and (not duration or time<=duration+.001) then
      local n,d=meter_at(time+.0000001)
      local point={time=time,bpm=bpm_at(time+.0000001),numerator=n,denominator=d,linear=linear and true or false}
      if time<.0000001 then result[1]=point else result[#result+1]=point end
    end
  end
  for _,point in ipairs(result) do check(point.bpm>=20 and point.bpm<=300,'Tempo must stay between 20 and 300 BPM. Check the REAPER tempo map.') end
  return result
end
local function summarize_tempo(map)
  local changes,meters=0,0
  for i=2,#map do
    if math.abs(map[i].bpm-map[i-1].bpm)>.001 or map[i].linear then changes=changes+1 end
    if map[i].numerator~=map[i-1].numerator or map[i].denominator~=map[i-1].denominator then meters=meters+1 end
  end
  return changes,meters
end
local function pack(path,metadata,files)
  local data=json(metadata);check(#data<8*1024*1024,'Export metadata is too large.')
  local output=assert(io.open(path,'wb'));local ok,err=pcall(function()
    assert(output:write('BKSP0001',string.pack('<I4',#data),data))
    for _,file in ipairs(files) do
      local input=assert(io.open(file.path,'rb'));local written=0
      local copied,reason=pcall(function() while true do local chunk=input:read(1024*1024);if not chunk then break end;assert(output:write(chunk));written=written+#chunk end end)
      input:close();assert(copied,reason);check(written==file.size,'Rendered audio changed during packaging.')
    end
  end)
  local closed,close_error=output:close();assert(ok,err);assert(closed,close_error)
end
function M.run(options)
  options=options or {}
  local saved,render_dir,temp,outputs=nil,nil,nil,{};local result,report_path
  local cleanup_files,render_dirs={},{}
  local diagnostic={exporterVersion=EXPORTER_VERSION,stage='startup',reaperVersion=reaper.GetAppVersion and reaper.GetAppVersion() or 'unknown',os=reaper.GetOS and reaper.GetOS() or 'unknown'}
  local ok,error_message=xpcall(function()
    check(reaper.GetPlayState()==0,'Stop REAPER playback before exporting.')
    check(math.abs(reaper.Master_GetPlayRate(0)-1)<.000001,'Set REAPER project playrate to 1.0 before exporting. Tempo-map changes are supported.')
    local _,project_file=reaper.EnumProjects(-1,'');check(project_file and project_file~='','Save this REAPER project before the first export.')
    local selected=export_buses(options.selectedOnly==true)
    local title=(project_file:match('([^/\\]+)$') or 'Song'):gsub('%.[Rr][Pp][Pp]$','')
    check(#title<=160,'Use a song title shorter than 160 bytes.')
    local final,destination=choose_output(title,project_file);if not final then return end
    diagnostic.output=final;diagnostic.stage='audio settings'
    local project_duration=reaper.GetProjectLength(0);check(project_duration>0 and project_duration<=86400,'The project has no valid song duration.')
    local section_list=regions(project_duration)
    -- The song runs from 0 to the end of the last region. Without regions, the whole project is exported.
    local duration=#section_list>0 and section_list[#section_list]['end'] or project_duration
    check(duration>0,'The song has no valid length. Add regions or items to the project.')
    local _,previous_format=reaper.GetProjExtState(0,'BenKenExport','format');local _,previous_audio=reaper.GetProjExtState(0,'BenKenExport','audio')
    local defaults=(previous_format~='' and previous_format or 'MP3,1')..','..(previous_audio~='' and previous_audio or 'YES')
    local accepted,settings=reaper.GetUserInputs('BenKen export V7 · song 0–'..string.format('%.1f',duration)..' s',3,'Format MP3/WAV,Channels 1 mono / 2 stereo,Audio YES / NO (NO = tempo & regions only)',defaults);if not accepted then return end
    local format,channels,audio=settings:upper():match('^%s*([%a%d]+)%s*,%s*([12])%s*,%s*(%a+)%s*$');check((format=='MP3' or format=='WAV') and (audio=='YES' or audio=='NO'),'Choose MP3 or WAV, channels 1 or 2, and audio YES or NO.');channels=tonumber(channels)
    local with_audio=audio=='YES'
    if not with_audio then selected={} end
    -- V7: no decoded-memory limit here; the native BenKen engine streams from disk. The package size limit below still applies.
    local tempos=tempo_map(duration)
    local tempo_changes,meter_changes=summarize_tempo(tempos)
    local _,project_id=reaper.GetProjExtState(0,'BenKenExport','projectId');local _,linked_file=reaper.GetProjExtState(0,'BenKenExport','projectFile')
    if project_id~='' and linked_file~='' and linked_file~=project_file then
      local answer=reaper.ShowMessageBox('This project has a different filename or location from its previous BenKen export.\n\nYES: create a separate BenKen song link (new song from a template).\nNO: keep the existing song link (only renamed or moved).\nCANCEL: do not export.','BenKen song link',3)
      if answer==2 then return end;if answer==6 then project_id='' end
    end
    if project_id=='' then project_id=guid(reaper.genGuid()) end
    local revision=guid(reaper.genGuid());report_path=final..'.error-'..revision..'.txt';check_writable(destination,revision)
    render_dir=destination..'/.BenKen-render-'..revision
    reaper.RecursiveCreateDirectory(render_dir,0);check_writable(render_dir,revision)
    saved=snapshot()
    for track in pairs(saved.solo) do reaper.SetMediaTrackInfo_Value(track,'I_SOLO',0) end
    for _,key in ipairs({'RENDER_TAILFLAG','RENDER_ADDTOPROJ','RENDER_NORMALIZE'}) do reaper.GetSetProjectInfo(0,key,0,true) end
    reaper.GetSetProjectInfo(0,'RENDER_SETTINGS',STEM_SOURCE,true);reaper.GetSetProjectInfo(0,'RENDER_BOUNDSFLAG',0,true);reaper.GetSetProjectInfo(0,'RENDER_STARTPOS',0,true);reaper.GetSetProjectInfo(0,'RENDER_ENDPOS',duration,true);reaper.GetSetProjectInfo(0,'RENDER_CHANNELS',channels,true);reaper.GetSetProjectInfo(0,'RENDER_SRATE',48000,true)
    reaper.GetSetProjectInfo_String(0,'RENDER_FORMAT',format=='MP3' and 'l3pm' or 'evaw',true);reaper.GetSetProjectInfo_String(0,'RENDER_FORMAT2','',true)
    local tracks,links,assets=array(),array(),array();local total=0
    for _,track in ipairs(selected) do
      local source_id=guid(reaper.GetTrackGUID(track));local _,name=reaper.GetTrackName(track);check(#name<=160,'A selected track name is too long.')
      check(source_id:match('^[0-9a-f%-]+$') and #source_id==36,'REAPER returned an invalid track ID.')
      local bus_dir=render_dir..'/'..source_id;render_dirs[#render_dirs+1]=bus_dir
      reaper.RecursiveCreateDirectory(bus_dir,0);check_writable(bus_dir,revision)
      diagnostic.bus=name;diagnostic.stage='configure render';diagnostic.files=nil;diagnostic.audio=nil
      reaper.SetOnlyTrackSelected(track);reaper.SetMediaTrackInfo_Value(track,'B_MUTE',0);reaper.GetSetProjectInfo_String(0,'RENDER_PATTERN',source_id,true)
      reaper.GetSetProjectInfo_String(0,'RENDER_FILE',bus_dir,true)
      local _,read_folder=reaper.GetSetProjectInfo_String(0,'RENDER_FILE','',false)
      local _,read_pattern=reaper.GetSetProjectInfo_String(0,'RENDER_PATTERN','',false)
      local actual={folder=read_folder,pattern=read_pattern,source=reaper.GetSetProjectInfo(0,'RENDER_SETTINGS',0,false),channels=reaper.GetSetProjectInfo(0,'RENDER_CHANNELS',0,false),start=reaper.GetSetProjectInfo(0,'RENDER_STARTPOS',0,false),finish=reaper.GetSetProjectInfo(0,'RENDER_ENDPOS',0,false),sampleRate=reaper.GetSetProjectInfo(0,'RENDER_SRATE',0,false)}
      diagnostic.settings=actual
      check(actual.folder==bus_dir and actual.pattern==source_id,'REAPER did not apply the temporary render folder or filename.')
      check(actual.source==STEM_SOURCE and actual.channels==channels and actual.sampleRate==48000 and math.abs(actual.start)<.001 and math.abs(actual.finish-duration)<.001,'REAPER did not apply the stem render settings. See the V7 diagnostic log.')
      diagnostic.stage='render';local rendered,render_error=pcall(reaper.Main_OnCommand,RENDER_ACTION,0)
      local files=rendered_files(bus_dir);diagnostic.files=array()
      for _,file in ipairs(files) do cleanup_files[#cleanup_files+1]=file.path;diagnostic.files[#diagnostic.files+1]=file.name end
      check(rendered,'Render failed for '..name..': '..tostring(render_error))
      diagnostic.stage='validate rendered audio';local target=select_audio(files,format,name)
      local input=io.open(target,'rb');check(input~=nil,'Render cancelled or failed for '..name..'.');local size=input:seek('end');input:close();check(size>0 and size<=160*1024*1024,'The rendered file is empty or exceeds 160 MiB: '..name)
      if reaper.PCM_Source_CreateFromFile then
        local source=reaper.PCM_Source_CreateFromFile(target);check(source~=nil,'The rendered stem could not be opened: '..name)
        local inspected,info=pcall(function()local length,is_qn=reaper.GetMediaSourceLength(source);return{length=length,isQN=is_qn,channels=reaper.GetMediaSourceNumChannels and reaper.GetMediaSourceNumChannels(source) or channels,sampleRate=reaper.GetMediaSourceSampleRate and reaper.GetMediaSourceSampleRate(source) or 48000}end)
        reaper.PCM_Source_Destroy(source);check(inspected,'Could not inspect rendered audio for '..name..': '..tostring(info));diagnostic.audio=info
        check(not info.isQN and math.abs(info.length-duration)<.3,'The rendered stem is incomplete: '..name)
        check(info.channels==channels and info.sampleRate==48000,'The rendered channel count or sample rate is wrong for '..name..'.')
      end
      total=total+size;check(total<=256*1024*1024,'The audio package exceeds 256 MiB. Choose MP3 or export fewer stems at a time.')
      local asset_id=source_id..'-'..revision;local filename=name..(format=='MP3' and '.mp3' or '.wav')
      tracks[#tracks+1]={id=source_id,assetId=asset_id,name=name,fileName=filename,fileBytes=size,stereo=channels==2,gain=1,pan=0,output=1,mute=false,solo=false,color=color(reaper.GetTrackColor(track)),muteGroups=array()}
      links[#links+1]={sourceId=source_id,trackId=source_id,name=name};assets[#assets+1]={id=asset_id,name=filename,type=format=='MP3' and 'audio/mpeg' or 'audio/wav',size=size};outputs[#outputs+1]={path=target,size=size}
      reaper.SetMediaTrackInfo_Value(track,'B_MUTE',saved.mute[track])
    end
    restore(saved);saved=nil
    local meter={numerator=tempos[1].numerator,denominator=tempos[1].denominator}
    local source={version=1,exporterVersion=EXPORTER_VERSION,audio=with_audio,projectId=project_id,revision=revision,title=title,duration=duration,regions=section_list,tempoMap=tempos,timeSignature=meter,tempoChanges=tempo_changes,meterChanges=meter_changes,trackLinks=links}
    local song={title=title,artist='',text='',duration=duration,originalBpm=tempos[1].bpm,timeSignature=meter,reaperSource=source,playback={masterGain=1,tracks=tracks}}
    local metadata={format='BenKen Stage Pro',version=6,appVersion='REAPER Export 1',exporterVersion=EXPORTER_VERSION,scope='song',state={songs=array({song}),sets={},set='',idx=0,opts={}},assets=assets}
    diagnostic.stage='save package';temp=final..'.'..revision..'.tmp';pack(temp,metadata,outputs);local renamed,reason=os.rename(temp,final);check(renamed,'The previous export was kept; the new package could not be saved: '..tostring(reason));temp=nil
    reaper.SetProjExtState(0,'BenKenExport','projectId',project_id);reaper.SetProjExtState(0,'BenKenExport','projectFile',project_file);reaper.SetProjExtState(0,'BenKenExport','folder',destination);reaper.SetProjExtState(0,'BenKenExport','format',format..','..channels);reaper.SetProjExtState(0,'BenKenExport','audio',audio);reaper.MarkProjectDirty(0)
    result={file=final,source=source};reaper.ShowMessageBox((with_audio and ('Exported '..#tracks..' stems') or 'Exported tempo and regions only (no audio)')..' and '..#section_list..' regions (0–'..string.format('%.2f',duration)..' seconds).\nTempo '..string.format('%.2f',tempos[1].bpm)..' BPM · '..meter.numerator..'/'..meter.denominator..' · '..tempo_changes..' tempo change(s) · '..meter_changes..' time-signature change(s).\n\n'..final..'\n\nSave this REAPER project to keep its BenKen link. Import the .benken file in BenKen: Settings > Songs & setlists > Import songs & projects > Import / update from REAPER.','BenKen export V7',0)
  end,function(err)return tostring(err) end)
  if saved then local restored,why=pcall(restore,saved);if not restored then diagnostic.restoreError=tostring(why)end end
  for _,file in ipairs(cleanup_files) do os.remove(file) end
  for i=#render_dirs,1,-1 do os.remove(render_dirs[i]) end
  if temp then os.remove(temp) end;if render_dir then os.remove(render_dir) end
  if not ok then
    diagnostic.error=error_message
    if report_path then
      local wrote=pcall(function()local report=assert(io.open(report_path,'wb'));local written=report:write('BenKen Export V7 diagnostic\n',json(diagnostic),'\n');local closed=report:close();assert(written and closed)end)
      if wrote then diagnostic.log=report_path;error_message=error_message..'\n\nDiagnostic log saved:\n'..report_path end
    end
    reaper.ShowMessageBox(error_message,'BenKen export V7 stopped',0);return nil,error_message
  end
  return result
end
M.json=json;M.array=array;M.regions=regions;M.tempo_map=tempo_map;M.export_buses=export_buses;M.rendered_files=rendered_files;M.select_audio=select_audio;M.choose_output=choose_output;M.VERSION=EXPORTER_VERSION
if not rawget(_G,'BENKEN_EXPORT_TEST') then M.run() end
return M
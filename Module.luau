local M = {}
M.DEBUG = true

local function log(...) if M.DEBUG then print("[Idea]", ...) end end
local function warnf(...) warn("[Idea]", ...) end

local Players = game:GetService("Players")
local CoreGui = cloneref and cloneref(game:GetService("CoreGui")) or game:GetService("CoreGui")
local genv = (getgenv and getgenv()) or getfenv(0)

local function getSource(scr)
	local ok, src = pcall(function() return scr.Source end)
	if ok and type(src) == "string" and #src > 0 then return src, "Source" end
	if decompile then
		local ok2, dec = pcall(decompile, scr)
		if ok2 and type(dec) == "string" and #dec > 0 then return dec, "decompile" end
	end
	return nil
end

-- require shim for ModuleScripts inside the .rbxm
local moduleCache, loading = {}, {}
local makeEnv

local function shimRequire(target)
	if typeof(target) == "Instance" and target:IsA("ModuleScript") then
		if moduleCache[target] ~= nil then return moduleCache[target] end
		if loading[target] then error("circular require: " .. target:GetFullName()) end
		loading[target] = true

		local src, method = getSource(target)
		if src then
			local fn, err = loadstring(src, "=" .. target.Name)
			if not fn then
				loading[target] = nil
				error("compile error in " .. target:GetFullName() .. ": " .. tostring(err))
			end
			setfenv(fn, makeEnv(target))
			local result = fn()
			moduleCache[target] = (result == nil) and true or result
			loading[target] = nil
			log("Module loaded:", target:GetFullName(), "(" .. method .. ")")
			return moduleCache[target]
		end

		loading[target] = nil
		local ok, res = pcall(require, target)
		if ok then moduleCache[target] = res return res end
		error("cannot load module " .. target:GetFullName() .. ": " .. tostring(res))
	end
	return require(target)
end

makeEnv = function(scr)
	return setmetatable({ script = scr, require = shimRequire }, { __index = genv, __newindex = genv })
end

function M.download(filename, url)
	local ok, res = pcall(function()
		writefile(filename, game:HttpGet(url))
		local objs = game:GetObjects(getcustomasset(filename))
		pcall(delfile, filename)
		return objs[1]
	end)
	if not ok or not res then warnf("download/load failed:", res) return nil end
	log("Loaded:", res.ClassName, res.Name)
	return res
end

function M.findGui(loaded)
	if loaded:IsA("ScreenGui") then return loaded end
	local g = loaded:FindFirstChildWhichIsA("ScreenGui", true)
	if not g then
		warnf("No ScreenGui in file. Contents:")
		for _, v in ipairs(loaded:GetDescendants()) do print("  ", v.ClassName, v:GetFullName()) end
	end
	return g
end

function M.mount(gui, opts)
	opts = opts or {}
	gui.Name = opts.name or "Idea"
	gui.DisplayOrder = 0
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Enabled = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	for _, v in ipairs(gui:GetDescendants()) do
		if v:IsA("LocalScript") or v:IsA("Script") then v.Enabled = false end
	end

	local guiCore = gui:Clone()
	for _, child in ipairs(guiCore:GetChildren()) do
		if child:IsA("Frame") and (not opts.hideName or child.Name == opts.hideName) then
			child.Visible = false
		end
	end

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local rg = CoreGui:FindFirstChild("RobloxGui")
	local hiddenFn = gethui or get_hidden_gui
	if rg then guiCore.Parent = rg
	elseif hiddenFn then guiCore.Parent = hiddenFn()
	else guiCore.Parent = CoreGui end

	return gui, guiCore
end

function M.runScripts(root)
	local ran, failed = 0, 0
	for _, v in ipairs(root:GetDescendants()) do
		if v:IsA("LocalScript") then
			local src, method = getSource(v)
			local fn, err
			if src then fn, err = loadstring(src, "=" .. v.Name) end
			if fn then
				setfenv(fn, makeEnv(v))
				task.spawn(function()
					local ok, e = xpcall(fn, function(m) return tostring(m) .. "\n" .. debug.traceback() end)
					if not ok then warnf("runtime error in", v:GetFullName(), e) end
				end)
				ran += 1
				log("Executed:", v:GetFullName(), "via", method)
			else
				failed += 1
				warnf("could not execute", v:GetFullName(), src and ("compile error: " .. tostring(err)) or "no source")
				v.Enabled = true
			end
		elseif v:IsA("Script") then
			log("Skipped server Script:", v:GetFullName())
		end
	end
	log(("Done. executed: %d, failed: %d"):format(ran, failed))
end

function M.start(filename, url, opts)
	if not (writefile and getcustomasset and loadstring) then
		warnf("executor missing writefile, getcustomasset or loadstring")
		return
	end
	local loaded = M.download(filename, url)
	if not loaded then return end
	local gui = M.findGui(loaded)
	if not gui then return end
	local main = M.mount(gui, opts)
	task.wait()
	M.runScripts(main)
	return main
end

M.require = shimRequire
return M
-- nvim-pack-lock.json pins plugins; from the read-only store vim.pack uses a writable copy, resynced when it changes
local config_dir = vim.fn.stdpath("config")

local function read(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local data = f:read("a")
  f:close()
  return data
end

local function write(path, data)
  local tmp = path .. ".tmp." .. vim.fn.getpid()
  local f = assert(io.open(tmp, "w"))
  local written, err = f:write(data)
  local closed, close_err = f:close()
  if not written or not closed then
    os.remove(tmp)
    error(err or close_err)
  end
  assert(vim.uv.fs_rename(tmp, path))
end

local function with_sync_lock(lock, sync)
  local pid_path = lock .. "/pid"
  local deadline = os.time() + 120
  while true do
    local acquired, err, code = vim.uv.fs_mkdir(lock, 448)
    if acquired then
      break
    end
    assert(code == "EEXIST", err)
    local pid = tonumber(read(pid_path))
    local expired = os.time() >= deadline
    if (pid and not vim.uv.kill(pid, 0)) or (not pid and expired) then
      if tonumber(read(pid_path)) == pid then
        local removed, unlink_err, unlink_code = vim.uv.fs_unlink(pid_path)
        assert(removed or unlink_code == "ENOENT", unlink_err)
        if removed or not pid then
          local rmd, rmd_err, rmd_code = vim.uv.fs_rmdir(lock)
          assert(rmd or rmd_code == "ENOENT" or rmd_code == "ENOTEMPTY", rmd_err)
        end
      end
    else
      assert(not expired, "Timed out waiting for " .. lock)
      vim.uv.sleep(100)
    end
  end

  local ok, err = pcall(function()
    vim.fn.writefile({ tostring(vim.fn.getpid()) }, pid_path)
    sync()
  end)
  vim.uv.fs_unlink(pid_path)
  assert(vim.uv.fs_rmdir(lock))
  assert(ok, err)
end

local function synced(revs)
  local installed = {}
  for _, p in ipairs(vim.pack.get(nil, { info = false })) do
    installed[p.spec.name] = p
  end
  for name, spec in pairs(revs) do
    local p = installed[name]
    if not p or not vim.uv.fs_stat(p.path) then
      return false
    end
    local head = vim.system({ "git", "rev-parse", "HEAD" }, { cwd = p.path, text = true }):wait()
    if head.code ~= 0 or vim.trim(head.stdout) ~= spec.rev then
      return false
    end
  end
  return true
end

local pack_add = vim.pack.add
vim.pack.add = function(specs, opts)
  return pack_add(specs, vim.tbl_extend("force", { confirm = false }, opts or {}))
end

if not vim.uv.fs_access(config_dir, "W") then
  local writable_config = vim.fs.joinpath(vim.fn.stdpath("data"), "nvim-pack-config")
  local committed = read(vim.fs.joinpath(config_dir, "nvim-pack-lock.json"))
  local seeded_path = vim.fs.joinpath(writable_config, "seeded-lock.json")

  -- only vim.pack's own calls: update's confirm buffer writes the lockfile long after update() returns
  local orig_stdpath = vim.fn.stdpath
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.stdpath = function(what)
    local info = debug.getinfo(2, "S")
    if what == "config" and info and info.source:find("vim/pack%.lua$") then
      return writable_config
    end
    return orig_stdpath(what)
  end

  if committed and committed ~= read(seeded_path) then
    local ok, err = pcall(vim.fn.mkdir, writable_config, "p")
    assert(ok or vim.fn.isdirectory(writable_config) == 1, err)
    with_sync_lock(writable_config .. "/sync.lock", function()
      if committed == read(seeded_path) then
        return
      end
      write(vim.fs.joinpath(writable_config, "nvim-pack-lock.json"), committed)
      -- vim.loader creates its cache directory on first use, which also races on a fresh install.
      vim.loader.enable()
      require("plugins.packs")
      vim.pack.update(nil, { target = "lockfile", force = true })
      if synced(vim.json.decode(committed).plugins) then
        write(seeded_path, committed)
      end
    end)
  end
end

vim.loader.enable()
require("config")
require("plugins")

local stale = vim.iter(vim.pack.get(nil, { info = false }))
    :filter(function(p) return not p.active end)
    :map(function(p) return p.spec.name end)
    :totable()
if #stale > 0 then
  vim.pack.del(stale)
end

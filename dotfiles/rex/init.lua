-- Managed by nix: dotfiles/rex/init.lua -> ~/.config/rex/init.lua
-- (programs.rex.config in modules/apps/rex.nix). `rex` is the global API.
---@diagnostic disable: undefined-global

-- Send Cmd-S to the terminal as super+s (kitty protocol) so nvim sees <D-s>
--rex.bind("cmd+s", "pane.send_key", { key = "cmd+s" })

---------------------------------------------------------------------------
-- Floating popup presets
--
-- Each preset opens a floating layer over the current window, running its
-- command in the focused pane's working directory. Quitting the program
-- closes the float (a quick failure stays open so you can read the error).
--
-- Reach them three ways:
--   * leader sequence:  cmd+;  then the preset's key   (e.g. cmd+; g)
--   * picker menu:      cmd+;  then space
--   * command palette:  search "Float: ..."
---------------------------------------------------------------------------

local TERM = "com.superlogical.terminal"
local SHELL = TERM .. ".shell"
local LEADER = "cmd+;"

-- Working directory the focused terminal last reported (OSC 7), as a path.
local function focused_cwd(ctx)
  local r = rex.block.call(TERM, "pwd", { block_id = ctx.block_id })
  if r == nil or r.pwd == nil or r.pwd == "" then return nil end
  local path = r.pwd:gsub("^file://[^/]*", "")
  return (path:gsub("%%(%x%x)", function(h)
    return string.char(tonumber(h, 16))
  end))
end

local function open_float(ctx, p)
  local _, err = rex.session.new_layer{
    bounds = p.bounds or { 0.05, 0.05, 0.9, 0.9 },
    focus = true,
    layout = {
      block = {
        flavor = SHELL,
        label = p.label,
        options = { command = p.command, cwd = focused_cwd(ctx) },
      },
    },
  }
  if err ~= nil then error(err, 0) end

  -- From a keypress, the app restores focus to the pane the key was pressed
  -- in after the action returns, undoing focus = true above. Re-selecting the
  -- window afterwards (queued client actions run after run returns) makes the
  -- app focus the window's last-focused block, which is now the float.
  if ctx.client_id ~= nil then
    local d = rex.session.describe_block{ block_id = ctx.block_id }
    local window_id = d and (d.window_id or (d.block and d.block.window_id))
    if window_id ~= nil then
      rex.client.queue("session.select", {
        session_id = ctx.session_id, window_id = window_id,
      })
    end
  end
end

-- tuicr: review uncommitted changes if the tree is dirty, else pick commits.
local tuicr_cmd = [[
if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  exec tuicr --working-tree
fi
exec tuicr
]]

local presets = {
  { key = "g", name = "lazygit", title = "Lazygit",
    command = { "lazygit" }, icon = "branch" },
  { key = "n", name = "nvim", title = "Neovim",
    command = { "nvim" }, icon = "code" },
  { key = "v", name = "tuicr", title = "tuicr (review diff)",
    command = { "sh", "-c", tuicr_cmd }, icon = "document" },
  { key = "y", name = "yazi", title = "Yazi",
    command = { "yazi" }, icon = "folder" },
  { key = "b", name = "btop", title = "btop",
    command = { "btop" }, icon = "server" },
  { key = "s", name = "shell", title = "Scratch shell",
    command = nil, icon = "terminal", bounds = { 0.15, 0.15, 0.7, 0.6 } },
}

local items = {}
for _, p in ipairs(presets) do
  p.label = p.label or p.name
  rex.action{
    name = "float_" .. p.name,
    title = "Float: " .. p.title,
    category = "Floats",
    run = function(ctx) open_float(ctx, p) end,
  }
  rex.bind(LEADER .. ">" .. p.key, "float_" .. p.name)
  items[#items + 1] = {
    id = p.name, title = p.title, icon = p.icon, detail = p.key,
  }
end

-- Menu of every preset, shown in the command palette.
rex.action{
  name = "float_menu",
  title = "Float: Menu…",
  category = "Floats",
  run = function(ctx)
    local choice = rex.ui.pick{
      title = "Open floating pane",
      placeholder = "Filter",
      items = items,
    }
    if choice == nil then return end
    for _, p in ipairs(presets) do
      if p.name == choice then return open_float(ctx, p) end
    end
  end,
}
rex.bind(LEADER .. ">space", "float_menu")

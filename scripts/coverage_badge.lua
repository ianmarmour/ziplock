--- Draws the test coverage badge for the README from a LuaCov report.
-- Usage: lua5.1 scripts/coverage_badge.lua <report> <badge>
-- @module coverage_badge

local LABEL = "coverage"
local LABEL_WIDTH = 61
local VALUE_WIDTH = 35

-- Colors by the lowest percentage they apply to, highest first. They match those of Shields, which draws the others.
local COLORS = {
   { minimum = 90, color = "#4c1" },
   { minimum = 75, color = "#dfb317" },
   { minimum = 0, color = "#e05d44" },
}

local TEMPLATE = [[
<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="20" role="img" aria-label="{label}: {value}">
  <title>{label}: {value}</title>
  <linearGradient id="shade" x2="0" y2="100%">
    <stop offset="0" stop-color="#bbb" stop-opacity=".1"/>
    <stop offset="1" stop-opacity=".1"/>
  </linearGradient>
  <clipPath id="corners"><rect width="{width}" height="20" rx="3" fill="#fff"/></clipPath>
  <g clip-path="url(#corners)">
    <rect width="{label_width}" height="20" fill="#555"/>
    <rect x="{label_width}" width="{value_width}" height="20" fill="{color}"/>
    <rect width="{width}" height="20" fill="url(#shade)"/>
  </g>
  <g fill="#fff" text-anchor="middle" font-family="Verdana,Geneva,DejaVu Sans,sans-serif" font-size="11">
    <text x="{label_x}" y="14">{label}</text>
    <text x="{value_x}" y="14">{value}</text>
  </g>
</svg>
]]

--- Read the total coverage from a report.
-- @param path string: Path to the report.
-- @return number or (nil, string): Percentage of lines that ran, rounded down, or nil and an error message.
local function read_total(path)
   local file, open_error = io.open(path, "r")
   if not file then
      return nil, "could not read the report: " .. open_error
   end
   local report = file:read("*a")
   file:close()

   local percentage = report:match("\nTotal%s+%d+%s+%d+%s+(%d+)[%d.]*%%")
   if not percentage then
      return nil, "no total in " .. path
   end
   return tonumber(percentage)
end

--- Pick the color for a percentage.
-- @param percentage number: Percentage of lines that ran.
-- @return string: Color as used in SVG.
local function get_color(percentage)
   for _, entry in ipairs(COLORS) do
      if percentage >= entry.minimum then
         return entry.color
      end
   end
   error("percentage must not be negative")
end

--- Draw the badge.
-- @param percentage number: Percentage of lines that ran.
-- @return string: The badge as SVG.
local function draw_badge(percentage)
   local values = {
      label = LABEL,
      value = ("%d%%"):format(percentage),
      color = get_color(percentage),
      width = LABEL_WIDTH + VALUE_WIDTH,
      label_width = LABEL_WIDTH,
      value_width = VALUE_WIDTH,
      label_x = LABEL_WIDTH / 2,
      value_x = LABEL_WIDTH + VALUE_WIDTH / 2,
   }
   return (TEMPLATE:gsub("{([%w_]+)}", values))
end

local report_path, badge_path = ...
assert(report_path and badge_path, "usage: coverage_badge.lua <report> <badge>")

local percentage = assert(read_total(report_path))
local badge = assert(io.open(badge_path, "w"))
assert(badge:write(draw_badge(percentage)))
badge:close()

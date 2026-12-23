--- Stands in for the buttons, textures, and menu entries of the game client.
-- @module spec.integration.fake_widgets
local fake_widgets = {}

--- Create a stand-in for a texture.
-- @return table: Texture that remembers whether it is shown.
local function create_texture()
   local texture = { is_shown = true }
   for _, name in ipairs({ "SetTexture", "SetTexCoord", "SetSize", "SetPoint", "SetDrawLayer" }) do
      texture[name] = function() end
   end
   function texture:SetShown(is_shown)
      self.is_shown = is_shown
   end
   return texture
end

--- Create a stand-in for an item button in the bag window.
-- @param bag number: Bag index.
-- @param slot number: Slot index in the bag.
-- @return table: The button.
function fake_widgets.create_item_button(bag, slot)
   local button = {}
   function button:GetBagID()
      return bag
   end
   function button:GetID()
      return slot
   end
   function button:CreateTexture()
      self.padlock = create_texture()
      return self.padlock
   end
   function button:HookScript(script, handler)
      assert(script == "OnMouseUp" and not self.on_mouse_up, "the button was hooked twice")
      self.on_mouse_up = handler
   end
   return button
end

--- Create a stand-in for a button of the game.
-- @param on_click function: What the game does when the button is clicked.
-- @return table: The button. Call `click` to click it.
function fake_widgets.create_button(on_click)
   local scripts = { OnClick = on_click }
   local button = {}
   function button:GetScript(script)
      return scripts[script]
   end
   function button:SetScript(script, handler)
      scripts[script] = handler
   end
   function button:click()
      scripts.OnClick(self, "LeftButton")
   end
   return button
end

--- Create a stand-in for a menu entry, which can hold more entries.
-- @param text string or nil: Label of the entry.
-- @param on_click function or nil: Called when the entry is clicked.
-- @return table: The entry.
function fake_widgets.create_entry(text, on_click)
   local entry = { text = text, on_click = on_click, entries = {} }
   for _, kind in ipairs({ "CreateButton", "CreateTitle", "CreateDivider", "CreateFrame" }) do
      entry[kind] = function(self, child_text, child_on_click)
         local child = fake_widgets.create_entry(child_text, child_on_click)
         child.kind = kind
         table.insert(self.entries, child)
         return child
      end
   end
   function entry:SetGridMode(_, columns)
      self.columns = columns
   end
   function entry:SetMaximumWidth() end
   function entry:AddInitializer(initializer)
      self.initializer = initializer
   end
   function entry:SetTooltip(fill)
      self.fill_tooltip = fill
   end
   return entry
end

return fake_widgets

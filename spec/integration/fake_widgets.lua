--- Stands in for the buttons, textures, and menus of the game client.
-- @module spec.integration.fake_widgets
local fake_widgets = {}

--- Create a stand-in for a texture.
-- @return table: Texture that remembers whether it is shown.
local function create_texture()
   local texture = { is_shown = true }
   for _, name in ipairs({ "SetTexture", "SetTexCoord", "SetSize", "SetPoint" }) do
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

--- Create a stand-in for a menu of the game.
-- @return table: The menu, with its `title`, and the functions to call for a click on each of its `options` by label.
function fake_widgets.create_menu()
   local menu = { options = {} }
   function menu:CreateTitle(text)
      self.title = text
   end
   function menu:CreateButton(text, on_click)
      self.options[text] = on_click
   end
   return menu
end

return fake_widgets

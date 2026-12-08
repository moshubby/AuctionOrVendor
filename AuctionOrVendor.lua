-- Auction or Vendor
-- Adds the lowest and average Auction House buyout (per item) to item
-- tooltips, right below the vendor sell price, plus a short verdict on
-- whether the item is worth more on the AH or at a vendor.
--
-- Prices come from scanning the Auction House:
--   * click the "Scan AH" button above the Auction House window, or /aov scan
--   * scans never run in combat: they pause until combat ends
--   * anything you search for yourself in the AH is recorded too

local ADDON = ...

local AH_CUT = 0.05          -- the AH keeps 5% of a sale
local CHUNK = 400            -- listings read per frame during a full scan
local PAGE_SIZE = NUM_AUCTION_ITEMS_PER_PAGE or 50
local PAGE_TIMEOUT = 10      -- seconds before a page query is sent again

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local db       -- AuctionOrVendorDB
local prices   -- price table for this realm + faction

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Auction or Vendor:|r " .. msg)
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

-- "12345" for plain items, "12345:678" for random-suffix items ("of the Bear")
local function KeyFromLink(link)
    if not link then return nil end
    local id, suffix = link:match("item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:|]*)")
    if not id then
        id = link:match("item:(%d+)")
        if not id then return nil end
    end
    if suffix and suffix ~= "" and suffix ~= "0" then
        return id .. ":" .. suffix
    end
    return id
end

local function Money(copper)
    copper = math.floor((copper or 0) + 0.5)
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
    if s > 0 then return string.format("%ds %dc", s, c) end
    return string.format("%dc", c)
end

local function Age(t)
    local d = time() - (t or 0)
    if d < 3600 then return "just now" end
    if d < 86400 then return string.format("%dh ago", math.floor(d / 3600)) end
    return string.format("%dd ago", math.floor(d / 86400))
end

-- Accumulates listings: acc[key] = { min, sum, units, n }
local function Add(acc, key, count, buyout)
    if not key or not count or count <= 0 or not buyout or buyout <= 0 then return end
    local unit = buyout / count
    local s = acc[key]
    if not s then
        s = { min = unit, sum = 0, units = 0, n = 0 }
        acc[key] = s
    elseif unit < s.min then
        s.min = unit
    end
    s.sum = s.sum + buyout
    s.units = s.units + count
    s.n = s.n + 1
end

-- Writes accumulated listings into the saved price table
local function Commit(acc)
    local now, items = time(), 0
    for key, s in pairs(acc) do
        prices[key] = {
            min = math.floor(s.min + 0.5),
            avg = math.floor(s.sum / s.units + 0.5),
            n = s.n,
            t = now,
        }
        items = items + 1
    end
    return items
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------

local scan = { active = false }
local passive -- data from searches the player makes themselves
local scanButton
local combat = false -- set from PLAYER_REGEN_DISABLED / _ENABLED

local driver = CreateFrame("Frame")

local function SetButtonText(text)
    if scanButton then scanButton:SetText(text) end
end

-- Idle button: "Scan AH", or greyed out "In combat"
local function UpdateButtonState()
    if not scanButton or scan.active then return end
    if combat then
        scanButton:SetText("In combat")
        scanButton:Disable()
    else
        scanButton:SetText("Scan AH")
        scanButton:Enable()
    end
end

local function FinishScan(cancelled)
    driver:SetScript("OnUpdate", nil)
    if not scan.active then return end
    scan.active = false
    if cancelled then
        Print("Scan stopped. Nothing was saved.")
    else
        local items = Commit(scan.acc)
        Print(string.format("Scan done: %d auctions, %d different items.", scan.listings or 0, items))
    end
    scan.acc = nil
    UpdateButtonState()
end

-- Legacy (classic) API -------------------------------------------------------

local function ReadLegacyListing(i)
    local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = GetAuctionItemInfo("list", i)
    local key = KeyFromLink(GetAuctionItemLink("list", i)) or (itemID and tostring(itemID))
    return key, count, buyout
end

-- Get-all scan: one query returns every auction; read it a chunk per frame
local function ProcessGetAll()
    if scan.paused then return end
    local last = math.min(scan.index + CHUNK - 1, scan.total)
    for i = scan.index, last do
        local key, count, buyout = ReadLegacyListing(i)
        Add(scan.acc, key, count, buyout)
    end
    scan.index = last + 1
    scan.listings = scan.total
    SetButtonText(string.format("%d%%", math.floor(100 * last / math.max(scan.total, 1))))
    if scan.index > scan.total then FinishScan() end
end

-- Page scan: used when the get-all query is on cooldown
local function PageDriver()
    if scan.paused then return end
    if scan.waiting then
        if GetTime() - scan.sentAt > PAGE_TIMEOUT then scan.waiting = false end
        return
    end
    if not CanSendAuctionQuery() then return end
    scan.waiting = true
    scan.sentAt = GetTime()
    QueryAuctionItems("", nil, nil, scan.page, false, nil, false, false, nil)
end

local function OnLegacyListUpdate()
    if scan.active then
        if scan.mode == "getall" then
            if scan.total then return end -- already reading
            scan.total = GetNumAuctionItems("list") or 0
            scan.index = 1
            if scan.total == 0 then FinishScan() return end
            driver:SetScript("OnUpdate", ProcessGetAll)
        elseif scan.mode == "page" and scan.waiting then
            if scan.paused then
                scan.waiting = false -- drop it; this page is asked for again after combat
                return
            end
            local batch, total = GetNumAuctionItems("list")
            for i = 1, batch do
                local key, count, buyout = ReadLegacyListing(i)
                Add(scan.acc, key, count, buyout)
            end
            scan.listings = (scan.listings or 0) + batch
            scan.page = scan.page + 1
            scan.waiting = false
            local pages = math.max(math.ceil((total or 0) / PAGE_SIZE), 1)
            SetButtonText(string.format("%d/%d", math.min(scan.page, pages), pages))
            if scan.page >= pages then FinishScan() end
        end
        return
    end

    -- Player's own search: record what is on screen, merging every page of the
    -- same search so items spread over several pages get the full picture.
    if passive and passive.page then
        local acc = {}
        local batch = GetNumAuctionItems("list")
        for i = 1, batch do
            local key, count, buyout = ReadLegacyListing(i)
            Add(acc, key, count, buyout)
        end
        passive.pages[passive.page] = acc

        local merged = {}
        for _, pageAcc in pairs(passive.pages) do
            for key, s in pairs(pageAcc) do
                local m = merged[key]
                if not m then
                    merged[key] = { min = s.min, sum = s.sum, units = s.units, n = s.n }
                else
                    if s.min < m.min then m.min = s.min end
                    m.sum = m.sum + s.sum
                    m.units = m.units + s.units
                    m.n = m.n + s.n
                end
            end
        end
        Commit(merged)
    end
end

if QueryAuctionItems then
    hooksecurefunc("QueryAuctionItems", function(text, _, _, page, _, _, getAll)
        if scan.active or getAll then return end
        if not text or text == "" then
            passive = nil -- browsing everything shows only a slice; don't record it
            return
        end
        if not passive or passive.text ~= text then
            passive = { text = text, pages = {} }
        end
        passive.page = page or 0
    end)
end

-- Modern API (C_AuctionHouse) ----------------------------------------------

local function ProcessReplicate()
    if scan.paused then return end
    local last = math.min(scan.index + CHUNK - 1, scan.total - 1)
    for i = scan.index, last do
        local _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
        local key = KeyFromLink(C_AuctionHouse.GetReplicateItemLink(i)) or (itemID and tostring(itemID))
        Add(scan.acc, key, count, buyout)
    end
    scan.index = last + 1
    scan.listings = scan.total
    SetButtonText(string.format("%d%%", math.floor(100 * scan.index / math.max(scan.total, 1))))
    if scan.index >= scan.total then FinishScan() end
end

local function OnReplicateUpdate()
    if not (scan.active and scan.mode == "replicate") or scan.total then return end
    scan.total = C_AuctionHouse.GetNumReplicateItems() or 0
    scan.index = 0
    if scan.total == 0 then FinishScan() return end
    driver:SetScript("OnUpdate", ProcessReplicate)
end

-- Start ----------------------------------------------------------------------

local ahOpen = false

local function StartScan()
    if scan.active then
        FinishScan(true)
        return
    end
    if not ahOpen then
        Print("Open the Auction House first.")
        return
    end
    if combat then
        Print("Can't scan while in combat.")
        return
    end

    scan = { active = true, acc = {}, listings = 0 }
    passive = nil

    if QueryAuctionItems then
        local canQuery, canQueryAll = CanSendAuctionQuery()
        if canQueryAll then
            scan.mode = "getall"
            Print("Full scan started. The game can freeze for a few seconds.")
            QueryAuctionItems("", nil, nil, 0, false, nil, true, false, nil)
            SetButtonText("Loading")
        else
            scan.mode = "page"
            scan.page = 0
            scan.waiting = false
            Print("Fast scan is on cooldown (15 min), scanning page by page. Click the button again to stop.")
            driver:SetScript("OnUpdate", PageDriver)
            SetButtonText("Scanning")
        end
    elseif C_AuctionHouse and C_AuctionHouse.ReplicateItems then
        scan.mode = "replicate"
        Print("Full scan started. The game can freeze for a few seconds.")
        C_AuctionHouse.ReplicateItems()
        SetButtonText("Loading")
    else
        scan.active = false
        Print("This client has no Auction House scan API.")
    end
end

-- Default spot: just above the window's top-right corner, so it never covers
-- anything. Shift-drag moves it; the spot is saved relative to the window.
local function PlaceScanButton()
    local parent = scanButton:GetParent()
    scanButton:ClearAllPoints()
    local pos = db.buttonPos
    if parent == UIParent then
        scanButton:SetPoint("TOP", UIParent, "TOP", 0, -120)
    elseif pos then
        scanButton:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", pos.x, pos.y)
    else
        scanButton:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", -24, 2)
    end
end

local function CreateScanButton()
    if scanButton then return end
    -- New-style AH window, classic AH window, or (if neither exists) a
    -- floating button shown while the AH is open.
    local parent = AuctionHouseFrame or AuctionFrame or UIParent
    scanButton = CreateFrame("Button", "AuctionOrVendorScanButton", parent, "UIPanelButtonTemplate")
    scanButton:SetSize(100, 22)
    scanButton:SetFrameStrata("HIGH")
    scanButton:SetClampedToScreen(true)
    scanButton:SetMovable(true)
    scanButton:RegisterForDrag("LeftButton")
    scanButton:SetScript("OnClick", StartScan)
    scanButton:SetScript("OnDragStart", function(self)
        if IsShiftKeyDown() and parent ~= UIParent then
            self.moving = true
            self:StartMoving()
        end
    end)
    scanButton:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = false
        self:StopMovingOrSizing()
        db.buttonPos = {
            x = self:GetLeft() - parent:GetLeft(),
            y = self:GetBottom() - parent:GetBottom(),
        }
        PlaceScanButton()
    end)
    scanButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Auction or Vendor")
        GameTooltip:AddLine("Scan every auction to update the prices in item tooltips.", 1, 1, 1, true)
        GameTooltip:AddLine("Never scans in combat: a running scan pauses until combat ends.", 0.6, 0.6, 0.6, true)
        if parent ~= UIParent then
            GameTooltip:AddLine("Shift-drag to move this button.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end)
    scanButton:SetScript("OnLeave", GameTooltip_Hide)
    PlaceScanButton()
    scanButton:SetText("Scan AH")
    UpdateButtonState()
end

local function ShowScanButton(show)
    -- A button on a Blizzard AH window shows and hides with that window
    if not scanButton or scanButton:GetParent() ~= UIParent then return end
    if show then scanButton:Show() else scanButton:Hide() end
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------

local GRAY = { 0.6, 0.6, 0.6 }
local LABEL = { 1, 0.82, 0 }

local function AddPriceLines(tt, link)
    if not prices then return end
    local key = KeyFromLink(link)
    if not key then return end

    local _, _, _, _, _, _, _, _, _, _, sellPrice, _, _, bindType = GetItemInfo(link)
    sellPrice = sellPrice or 0

    -- The default UI only shows the sell price at a merchant; show it always
    if db.showVendor and not tt.shownMoneyFrames and sellPrice > 0 then
        tt:AddDoubleLine("Vendor", Money(sellPrice), LABEL[1], LABEL[2], LABEL[3], 1, 1, 1)
    end

    local p = prices[key] or prices[key:match("^%d+")]
    if p then
        tt:AddDoubleLine("AH lowest", Money(p.min), LABEL[1], LABEL[2], LABEL[3], 1, 1, 1)
        tt:AddDoubleLine("AH average", Money(p.avg), LABEL[1], LABEL[2], LABEL[3], 1, 1, 1)
        tt:AddDoubleLine(" ", string.format("%d listed, %s", p.n, Age(p.t)), 1, 1, 1, GRAY[1], GRAY[2], GRAY[3])

        if db.showVerdict and sellPrice > 0 then
            local ahNet = p.min * (1 - AH_CUT)
            if ahNet > sellPrice then
                tt:AddLine(string.format("Auction it  (+%s)", Money(ahNet - sellPrice)), 0.2, 1, 0.2)
            else
                tt:AddLine("Vendor it", 1, 0.6, 0.2)
            end
        end
    elseif bindType ~= 1 and bindType ~= 4 then -- not Bind on Pickup / quest item
        tt:AddDoubleLine("AH", "no data", LABEL[1], LABEL[2], LABEL[3], GRAY[1], GRAY[2], GRAY[3])
    end
    tt:Show() -- resize for the new lines
end

local hooked = {}

local function OnTooltipItem(tt)
    if tt.aovDone or not tt.GetItem then return end
    local _, link = tt:GetItem()
    if not link then return end
    tt.aovDone = true
    AddPriceLines(tt, link)
end

local function HookTooltip(tt)
    if not tt or hooked[tt] then return end
    hooked[tt] = true
    tt:HookScript("OnTooltipCleared", function(self) self.aovDone = nil end)
end

local TOOLTIPS = {
    "GameTooltip", "ItemRefTooltip",
    "ShoppingTooltip1", "ShoppingTooltip2",
    "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2",
}

local function SetupTooltips()
    for _, name in ipairs(TOOLTIPS) do HookTooltip(_G[name]) end

    if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
            HookTooltip(tt)
            OnTooltipItem(tt)
        end)
    else
        for _, name in ipairs(TOOLTIPS) do
            local tt = _G[name]
            if tt then tt:HookScript("OnTooltipSetItem", OnTooltipItem) end
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("PLAYER_LOGIN")
driver:RegisterEvent("AUCTION_HOUSE_SHOW")
driver:RegisterEvent("AUCTION_HOUSE_CLOSED")
driver:RegisterEvent("PLAYER_REGEN_DISABLED")
driver:RegisterEvent("PLAYER_REGEN_ENABLED")
if QueryAuctionItems then
    driver:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
elseif C_AuctionHouse then
    driver:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
end

driver:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        AuctionOrVendorDB = AuctionOrVendorDB or {}
        db = AuctionOrVendorDB
        db.realms = db.realms or {}
        if db.showVendor == nil then db.showVendor = true end
        if db.showVerdict == nil then db.showVerdict = true end
    elseif event == "PLAYER_LOGIN" then
        local realm = (GetRealmName() or "?") .. "-" .. (UnitFactionGroup("player") or "?")
        db.realms[realm] = db.realms[realm] or {}
        prices = db.realms[realm]
        combat = InCombatLockdown() and true or false -- e.g. /reload in combat
        SetupTooltips()
    elseif event == "AUCTION_HOUSE_SHOW" then
        ahOpen = true
        CreateScanButton()
        ShowScanButton(true)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        ahOpen = false
        passive = nil
        if scan.active then FinishScan(true) end
        ShowScanButton(false)
    elseif event == "PLAYER_REGEN_DISABLED" then
        combat = true
        if scan.active and not scan.paused then
            scan.paused = true
            SetButtonText("Paused")
            Print("Combat started: scan paused.")
        end
        UpdateButtonState()
    elseif event == "PLAYER_REGEN_ENABLED" then
        combat = false
        if scan.active and scan.paused then
            scan.paused = false
            if scan.mode == "page" then scan.sentAt = GetTime() end -- fresh timeout
            SetButtonText("Scanning")
            Print("Combat over: scan resumed.")
        end
        UpdateButtonState()
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        OnLegacyListUpdate()
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        OnReplicateUpdate()
    end
end)

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------

SLASH_AUCTIONORVENDOR1 = "/aov"
SLASH_AUCTIONORVENDOR2 = "/auctionorvendor"
SlashCmdList.AUCTIONORVENDOR = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "scan" then
        StartScan()
    elseif cmd == "vendor" then
        db.showVendor = not db.showVendor
        Print("Vendor price line " .. (db.showVendor and "on." or "off (only shown at a merchant)."))
    elseif cmd == "verdict" then
        db.showVerdict = not db.showVerdict
        Print("Auction/vendor verdict " .. (db.showVerdict and "on." or "off."))
    elseif cmd == "button" then
        db.buttonPos = nil
        if scanButton then PlaceScanButton() end
        Print("Scan button moved back to its default spot.")
    elseif cmd == "clear" then
        wipe(prices)
        Print("Prices for this realm and faction cleared.")
    else
        local n = 0
        for _ in pairs(prices or {}) do n = n + 1 end
        Print(string.format("%d items priced on this realm.", n))
        Print("/aov scan - scan the Auction House (AH must be open)")
        Print("/aov vendor - toggle the vendor price line")
        Print("/aov verdict - toggle the 'Auction it / Vendor it' line")
        Print("/aov button - move the Scan button back to its default spot")
        Print("/aov clear - forget all prices for this realm")
    end
end

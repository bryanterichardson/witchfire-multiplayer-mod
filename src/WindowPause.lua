-- The launcher records focus losses for this game window only. Ignore
-- existing pauses, the title screen, tutorials, and expired events.
local WindowPause={}
WindowPause.__index=WindowPause
local function valid(w) return w and w:IsValid() end
local function read(self)
    local f=io.open(self.file,"rb")
    if not f then return end
    local line=f:read(32)
    f:close()
    if not line then return end
    local id,at=line:match("^(%d+)%.(%d+)!$")
    if not id or id==self.seen then return end
    self.seen=id
    local elapsed=os.time()-tonumber(at)
    if elapsed>=0 and elapsed<3 then return id end
end
local function isOpen(w)
    return valid(w) and w:IsVisible()
end
local function step(self,pc,pawn)
    local paused=self.gs:IsGamePaused(pawn)
    if self.check then
        self.check=self.check-1
        if not paused then self.check=nil self.log("focus resumed")
        elseif self.check==0 then self.check=nil self.log("focus still paused") end
    end
    local id=read(self)
    if not paused then
        self.since=0
        self.handled=false
    else
        self.since=self.since+1
        if pc:WasInputKeyJustPressed(self.escape) or pc:WasInputKeyJustPressed(self.menu) then
            self.pending=nil
            self.handled=true
        end
    end
    if id then self.log("focus lost "..id.." pauseTicks="..self.since) end
    if id and not self.handled and self.since<=3 then
        self.pending,self.left=id,18
    end
    if not self.pending then return end
    self.left=self.left-1
    if self.left<=0 then self.pending=nil return end
    if not paused then return end
    for _,w in ipairs(FindAllOf("WBP_Popup_Tutorial_C") or {}) do
        if isOpen(w) then self.pending=nil self.handled=true return end
    end
    local panel
    for _,w in ipairs(FindAllOf("WBP_OVM_MenuPanel_GamePaused_C") or {}) do
        if isOpen(w) and w:GetFullName():match(" /Engine/Transient%..+%.WidgetTree%.GamePausedPanel$") and
           isOpen(w.ResumeButton) and w.ResumeButton:GetIsEnabled() then
            if panel then return end
            panel=w
        end
    end
    if not panel then return end
    self.log("focus resume "..self.pending)
    self.handled,self.pending=true,nil
    panel:BndEvt__WBP_OVM_MenuPanel_GamePaused_ResumeButton_K2Node_ComponentBoundEvent_0_ButtonClicked__DelegateSignature()
    self.check=12
end
function WindowPause.new(root,gs,log)
    return setmetatable({file=root.."\\focus.local",gs=gs,log=log,since=10,escape={KeyName=FName("Escape")},
        menu={KeyName=FName("Gamepad_Special_Right")}},WindowPause)
end
function WindowPause:tick(pc,pawn)
    if self.off then return end
    local ok,msg=pcall(step,self,pc,pawn)
    if not ok then self.off=true self.log("focus tracking skipped "..tostring(msg)) end
end
return WindowPause

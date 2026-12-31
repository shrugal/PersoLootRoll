Sim.StartDungeon()
Sim.ReceiveRoll(Sim.HAMMER, "Thrynn")
Sim.ReceiveRoll(Sim.HELM, "Kazzara")
PLR:HandleChatCommand("rolls")
Sim.Tick(5)
for i = 1, 4 do _G["StaticPopup" .. i]:Hide() end

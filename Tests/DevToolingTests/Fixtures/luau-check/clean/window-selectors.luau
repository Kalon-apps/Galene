--!strict
galene.command("Window selectors", function(ctx: ConfigContext)
    local id = ctx.windowId
    if not id then return end
    galene.dispatch("window", "move-to-workspace", id, 2)
    galene.dispatch("window", "move-column-to-index", id, 1)
    galene.dispatch("window", "place-in-own-column", id, 2)
    galene.dispatch("window", "assign-to-scratchpad", id, 1)
end)

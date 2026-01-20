-- ============================================
-- SCP BREACH SYSTEM - ENHANCED VERSION
-- ============================================

-- Multilingual configuration
local LANGUAGES = {
    fr = {
        sabotage = "Sabotage des verrous... (%ds)",
        door_open = "Porte ouverte ! Fuyez !",
        cooldown_wait = "Sécurité renforcée. Attendez %ds.",
        breach_active = "Une brèche est déjà en cours.",
        breach_alert = "🚨 [ALERTE] Tentative d'effraction en zone %s !",
        breach_stopped = "Brèche stoppée et porte verrouillée.",
        breach_contained = "🔒 [INFO] La brèche de %s a été contenue.",
        team_only = "Seuls les membres de l'équipe peuvent utiliser cette commande.",
        no_config = "Aucune configuration de brèche pour votre équipe.",
        door_closing = "La porte se referme dans %ds...",
        breach_failed = "Brèche échouée : vous n'êtes plus dans les conditions requises."
    },
    en = {
        sabotage = "Sabotaging locks... (%ds)",
        door_open = "Door opened! Escape!",
        cooldown_wait = "Security reinforced. Wait %ds.",
        breach_active = "A breach is already in progress.",
        breach_alert = "🚨 [ALERT] Breach attempt in %s zone!",
        breach_stopped = "Breach stopped and door locked.",
        breach_contained = "🔒 [INFO] %s breach has been contained.",
        team_only = "Only team members can use this command.",
        no_config = "No breach configuration for your team.",
        door_closing = "Door closing in %ds...",
        breach_failed = "Breach failed: you no longer meet the requirements."
    },
    de = {
        sabotage = "Sabotage der Schlösser... (%ds)",
        door_open = "Tür geöffnet! Flucht!",
        cooldown_wait = "Sicherheit verstärkt. Warten Sie %ds.",
        breach_active = "Ein Bruch ist bereits im Gange.",
        breach_alert = "🚨 [ALARM] Einbruchsversuch in Zone %s!",
        breach_stopped = "Bruch gestoppt und Tür verriegelt.",
        breach_contained = "🔒 [INFO] %s Bruch wurde eingedämmt.",
        team_only = "Nur Teammitglieder können diesen Befehl verwenden.",
        no_config = "Keine Bruchkonfiguration für Ihr Team.",
        door_closing = "Tür schließt in %ds...",
        breach_failed = "Bruch fehlgeschlagen: Sie erfüllen die Anforderungen nicht mehr."
    },
    es = {
        sabotage = "Saboteando cerraduras... (%ds)",
        door_open = "¡Puerta abierta! ¡Escapa!",
        cooldown_wait = "Seguridad reforzada. Espere %ds.",
        breach_active = "Ya hay una brecha en curso.",
        breach_alert = "🚨 [ALERTA] ¡Intento de intrusión en zona %s!",
        breach_stopped = "Brecha detenida y puerta bloqueada.",
        breach_contained = "🔒 [INFO] La brecha de %s ha sido contenida.",
        team_only = "Solo los miembros del equipo pueden usar este comando.",
        no_config = "No hay configuración de brecha para su equipo.",
        door_closing = "La puerta se cierra en %ds...",
        breach_failed = "Brecha fallida: ya no cumple con los requisitos."
    }
}

-- SCP configuration
local breachConfig = {
    [TEAM_173] = {
        doorName = "door_scp_173",
        time = 10,
        duration = 10,
        cooldown = 120,
        requireAlive = true,
        sound = {
            start = "buttons/button10.wav",
            open = "doors/door_metal_large_open1.wav",
            close = "doors/door_metal_large_close2.wav"
        }
    },
    -- Example of other SCPs
    -- [TEAM_106] = {
    --     doorName = "door_scp_106",
    --     time = 15,
    --     duration = 12,
    --     cooldown = 180,
    --     requireAlive = true
    -- },
}

-- Global variables
local activeTimers = {}
local cooldownEndTimes = {}
local breachWarnings = {}

-- ConVar for language (default: english) - Change with breach_language [language] in the server console
local languageCVar = CreateConVar("breach_language", "en", FCVAR_ARCHIVE, "Breach system language (fr, en, de, es)")

-- Function to get translations
local function GetText(key, ...)
    local lang = languageCVar:GetString()
    local langTable = LANGUAGES[lang] or LANGUAGES.fr
    local text = langTable[key] or LANGUAGES.fr[key] or key
    
    if ... then
        return string.format(text, ...)
    end
    return text
end

if SERVER then
    -- Network channel declarations
    util.AddNetworkString("NotifyBreach")
    util.AddNetworkString("NotifyStopBreach")
    util.AddNetworkString("NotifyBreachProgress")
    util.AddNetworkString("SyncLanguage")
    
    -- Function to manipulate doors
    local function TriggerDoor(doorName, action, config)
        local doorFound = false
        for _, ent in ipairs(ents.FindByName(doorName)) do
            if IsValid(ent) then
                doorFound = true
                ent:Fire("Unlock")
                ent:Fire(action)
                
                -- Play appropriate sound
                if config and config.sound then
                    local soundFile = (action == "Open" and config.sound.open) or config.sound.close
                    if soundFile then
                        ent:EmitSound(soundFile)
                    end
                end
            end
        end
        return doorFound
    end
    
    -- Function to check breach conditions
    local function CanBreach(ply, config)
        if not IsValid(ply) then return false, "invalid_player" end
        if config.requireAlive and not ply:Alive() then return false, "not_alive" end
        return true, nil
    end
    
    -- Synchronize language with clients
    hook.Add("PlayerInitialSpawn", "SyncBreachLanguage", function(ply)
        timer.Simple(1, function()
            if IsValid(ply) then
                net.Start("SyncLanguage")
                net.WriteString(languageCVar:GetString())
                net.Send(ply)
            end
        end)
    end)
    
    -- Command handling
    hook.Add("PlayerSay", "HandleBreachCommands", function(ply, text)
        local cmd = string.lower(text)
        
        -- /breach command
        if cmd == "/breach" then
            local scpTeam = ply:Team()
            local config = breachConfig[scpTeam]
            local sid = ply:SteamID()
            
            if not config then
                ply:ChatPrint(GetText("no_config"))
                return ""
            end
            
            -- Condition checking
            local canBreach, reason = CanBreach(ply, config)
            if not canBreach then
                ply:ChatPrint(GetText("breach_failed"))
                return ""
            end
            
            -- Cooldown check
            if cooldownEndTimes[sid] and cooldownEndTimes[sid] > CurTime() then
                local remaining = math.ceil(cooldownEndTimes[sid] - CurTime())
                ply:ChatPrint(GetText("cooldown_wait", remaining))
                return ""
            end
            
            if activeTimers[sid] then
                ply:ChatPrint(GetText("breach_active"))
                return ""
            end
            
            -- Starting the breach
            local timerID = "BreachTimer_" .. sid
            activeTimers[sid] = timerID
            
            ply:ChatPrint(GetText("sabotage", config.time))
            
            -- Starting sound
            if config.sound and config.sound.start then
                ply:EmitSound(config.sound.start)
            end
            
            -- Global alert
            net.Start("NotifyBreach")
            net.WriteString(GetText("breach_alert", team.GetName(scpTeam)))
            net.Broadcast()
            
            -- Periodic warnings
            local warningTimer = "BreachWarning_" .. sid
            breachWarnings[sid] = 0
            timer.Create(warningTimer, 1, config.time, function()
                if not IsValid(ply) then
                    timer.Remove(warningTimer)
                    return
                end
                
                breachWarnings[sid] = (breachWarnings[sid] or 0) + 1
                local remaining = config.time - breachWarnings[sid]
                
                if remaining > 0 and remaining <= 3 then
                    net.Start("NotifyBreachProgress")
                    net.WriteInt(remaining, 8)
                    net.Broadcast()
                end
            end)
            
            -- Main timer
            timer.Create(timerID, config.time, 1, function()
                timer.Remove(warningTimer)
                breachWarnings[sid] = nil
                
                if not CanBreach(ply, config) or ply:Team() ~= scpTeam then
                    ply:ChatPrint(GetText("breach_failed"))
                    activeTimers[sid] = nil
                    return
                end
                
                -- Opening the door
                local doorOpened = TriggerDoor(config.doorName, "Open", config)
                
                if doorOpened then
                    ply:ChatPrint(GetText("door_open"))
                    cooldownEndTimes[sid] = CurTime() + config.cooldown
                    
                    -- Closing warning
                    timer.Simple(config.duration - 3, function()
                        if IsValid(ply) then
                            ply:ChatPrint(GetText("door_closing", 3))
                        end
                    end)
                    
                    -- Automatic closing
                    timer.Simple(config.duration, function()
                        TriggerDoor(config.doorName, "Close", config)
                    end)
                end
                
                activeTimers[sid] = nil
            end)
            
            return ""
            
        -- /stopbreach command
        elseif cmd == "/stopbreach" then
            local sid = ply:SteamID()
            local timerID = activeTimers[sid]
            local warningTimer = "BreachWarning_" .. sid
            local config = breachConfig[ply:Team()]
            
            if timerID and timer.Exists(timerID) then
                timer.Remove(timerID)
                timer.Remove(warningTimer)
                activeTimers[sid] = nil
                breachWarnings[sid] = nil
                
                if config then
                    TriggerDoor(config.doorName, "Close", config)
                end
                
                ply:ChatPrint(GetText("breach_stopped"))
                
                net.Start("NotifyStopBreach")
                net.WriteString(GetText("breach_contained", team.GetName(ply:Team())))
                net.Broadcast()
            end
            
            return ""
        end
    end)
    
    -- Cleanup on player death
    hook.Add("PlayerDeath", "CleanupBreachOnDeath", function(ply)
        local sid = ply:SteamID()
        local timerID = activeTimers[sid]
        
        if timerID and timer.Exists(timerID) then
            timer.Remove(timerID)
            timer.Remove("BreachWarning_" .. sid)
            activeTimers[sid] = nil
            breachWarnings[sid] = nil
            
            local config = breachConfig[ply:Team()]
            if config then
                TriggerDoor(config.doorName, "Close", config)
            end
        end
    end)
end

if CLIENT then
    -- Receive language
    net.Receive("SyncLanguage", function()
        local lang = net.ReadString()
        RunConsoleCommand("breach_language", lang)
    end)
    
    -- Breach notification
    net.Receive("NotifyBreach", function()
        local msg = net.ReadString()
        chat.AddText(Color(255, 0, 0), msg)
        surface.PlaySound("ambient/alarms/warningbell1.wav")
    end)
    
    -- Stop notification
    net.Receive("NotifyStopBreach", function()
        local msg = net.ReadString()
        chat.AddText(Color(0, 255, 0), msg)
    end)
    
    -- Breach progress
    net.Receive("NotifyBreachProgress", function()
        local remaining = net.ReadInt(8)
        chat.AddText(Color(255, 165, 0), "⚠️ ", Color(255, 255, 255), "Breach imminent: " .. remaining .. "s")
        surface.PlaySound("buttons/button17.wav")
    end)
end

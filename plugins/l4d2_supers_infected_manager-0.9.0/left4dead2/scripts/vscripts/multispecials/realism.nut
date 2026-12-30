// GPL-3.0-or-later. Based on the supplied Solo Debug Tool's DirectorOptions
// snapshot/restore approach. The scope is private to this plugin.
if (!("MSpecialsBridge" in getroottable()))
{
    ::MSpecialsBridge <-
    {
        saved = [],
        classKeys = ["SmokerLimit", "BoomerLimit", "HunterLimit", "SpitterLimit", "JockeyLimit", "ChargerLimit"],

        function Targets()
        {
            local options = DirectorScript.GetDirectorOptions()
            local tables = []
            if (options != null) tables.append(options)
            if ("SessionOptions" in getroottable() && typeof ::SessionOptions == "table" && ::SessionOptions != options)
                tables.append(::SessionOptions)
            return tables
        },

        function Restore()
        {
            foreach (scope in this.saved)
            {
                foreach (entry in scope.entries)
                {
                    // Leave later changes made by a campaign or another plugin intact.
                    if (!scope.target.rawin(entry.key) || scope.target.rawget(entry.key) != entry.applied)
                        continue
                    if (entry.existed) scope.target.rawset(entry.key, entry.original)
                    else delete scope.target[entry.key]
                }
            }
            this.saved = []
            return "OK"
        },

        function Apply(values)
        {
            this.Restore()
            local tables = this.Targets()
            if (tables.len() == 0) return "ERR"
            try
            {
                foreach (target in tables)
                {
                    local entries = []
                    this.saved.append({ target = target, entries = entries })
                    foreach (key, value in values)
                    {
                        local exists = target.rawin(key)
                        entries.append({ key = key, existed = exists, original = exists ? target.rawget(key) : null, applied = value })
                        target.rawset(key, value)
                    }
                }
                return "OK"
            }
            catch (error)
            {
                this.Restore()
                return "ERR"
            }
        },

        function DirectorMode(maximum, dominators, seconds, flow, assault, aggressive, challenge, baseLimit, forceMode, classes)
        {
            local values =
            {
                MaxSpecials = maximum,
                ActiveChallenge = challenge,
                cm_BaseSpecialLimit = baseLimit,
                DominatorLimit = dominators,
                cm_DominatorLimit = dominators,
                SpecialRespawnInterval = seconds
            }
            // Update mutation overrides when the active script uses them. On ordinary
            // campaigns a new cm_ key would mask later changes to the normal map key.
            foreach (target in this.Targets())
            {
                if ("cm_MaxSpecials" in target) values.rawset("cm_MaxSpecials", maximum)
                if ("cm_SpecialRespawnInterval" in target) values.rawset("cm_SpecialRespawnInterval", seconds)
            }
            if (flow >= 0) values.RelaxMaxFlowTravel <- flow
            if (assault >= 0) values.SpecialInfectedAssault <- assault
            if (aggressive >= 0) values.cm_AggressiveSpecials <- aggressive
            if (forceMode == 1) values.LockTempo <- 1
            if (forceMode == 2) values.ShouldAllowSpecialsWithTank <- 1
            foreach (index, key in this.classKeys) values[key] <- classes[index]
            return this.Apply(values)
        },

        function StopSpawns()
        {
            local values =
            {
                MaxSpecials = 0, cm_MaxSpecials = 0, DominatorLimit = 0, cm_DominatorLimit = 0,
                CommonLimit = 0, cm_CommonLimit = 0, MobMaxPending = 0, MobMinSize = 0, MobMaxSize = 0,
                TankLimit = 0, cm_TankLimit = 0, WitchLimit = 0, cm_WitchLimit = 0
            }
            foreach (key in this.classKeys) values[key] <- 0
            return this.Apply(values)
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later

enum DeathPolicy
{
    CountDead,
    CountLiving,
    DeductDead
}

enum struct TeamPopulation
{
    int humans;
    int members;
    int dead;
    int spectators;

    void Read(bool bots)
    {
        this.humans = this.members = this.dead = this.spectators = 0;
        for (int client = 1; client <= MaxClients; client++)
        {
            if (!IsClientInGame(client) || IsClientInKickQueue(client)) continue;
            int team = GetClientTeam(client);
            bool human = !IsFakeClient(client);
            if (team == 1 && human) this.spectators++;
            if (team != 2) continue;
            if (human) this.humans++;
            if (!human && !bots) continue;
            this.members++;
            if (!IsPlayerAlive(client)) this.dead++;
        }
    }

    int Count(DeathPolicy policy)
    {
        return policy == CountLiving ? this.members - this.dead : this.members;
    }
}

// Picking the base and reading it are separate operations. Status queries and
// roster changes always use the same draw until the next wave/round.
enum struct BaseRange
{
    int low;
    int high;
    int value;

    void Update(ConVar minimum, ConVar maximum, bool reroll = false)
    {
        int lo = minimum.IntValue, hi = maximum.IntValue;
        if (hi < lo) hi = lo;
        if (!reroll && this.low == lo && this.high == hi) return;
        this.low = lo;
        this.high = hi;
        this.value = hi == lo ? lo : GetRandomInt(lo, hi);
    }
}

int ScaledQuantity(TeamPopulation team, int base, bool scale, DeathPolicy policy,
    int threshold, int step, float increment, int lossPerDeath, int cap, int &gain, int &loss)
{
    gain = loss = 0;
    if (!team.humans) return 0;
    int extra = team.Count(policy) - threshold;
    if (scale && extra > 0)
        gain = RoundToNearest(float(extra / step) * increment);
    int total = base + gain;
    if (scale && policy == DeductDead && team.members > threshold && total > 4)
    {
        loss = team.dead * lossPerDeath;
        if (loss > total - 4) loss = total - 4;
        total -= loss;
    }
    return total > cap ? cap : total;
}

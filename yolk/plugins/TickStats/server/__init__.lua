-- TickStats: logs the dedicated server's tick statistics, which KYBER reports every 10 seconds.
-- The yolk loads it when the egg's "Log Tick Stats" variable (KYBER_TICK_STATS) is 1.
-- A healthy 30 Hz server shows tps close to 30 and a worst tick time well under one tick.
-- The tick times are printed as KYBER passes them on, without assuming their unit.

EventManager.Listen("DedicatedServer:PerformanceStatsMessage", function(tps, avgTickTime, worstTickTime)
    print(string.format("[TickStats] tps %.2f, average tick time %.4f, worst tick time %.4f",
        tps, avgTickTime, worstTickTime))
end)

print("[TickStats] loaded: one line every 10 seconds")

# Decisions

## A native plugin, not WebAssembly

The spec preferred WebAssembly if it met the load target. It can't be used safely:

- Calx's `std.crypto` doesn't exist on wasm32 (the build fails).
- The host's `random_bytes` for plugins is seeded, so keys and IVs made from it could be predicted
  or repeated.

So the plugin is native, with keys, IVs and connection ids from the operating system
(`std.crypto.random_bytes`, `Uuid.random`). The speed points the same way, for 160-byte frames:

| Cipher | Time a packet | At 24,500 packets a second |
| --- | --- | --- |
| `std.crypto` AES-128-GCM with a random IV, native | 408 ns | about 10 ms a second |
| AES-128-CBC written in Calx, native | 4,550 ns | about 110 ms a second |
| The same as wasm32, run by V8 | 8,911 ns | about 220 ms a second |

Run the benchmark with the files in `tools/bench/`. AES-128-CBC, needed only for the 2.5 mod, is
written in Calx and checked against the FIPS-197 and NIST vectors.

The bundle holds a Linux x64 library. A WebAssembly build that would run elsewhere isn't offered,
for the reason above.

## Messages from the network thread wait for the tick

A client's payload arrives on the network thread, which can't reach the live instance, and a
message-kind call of the instance can't send to players. Payloads are queued and handled at the
end of the next tick.

## The secret waits for the client's channels

In play, Calcite drops a payload on a channel the client hasn't announced with
`minecraft:register`, and says nothing to the plugin. A client's request for a secret can reach the
server before its announcement, and it asks only once. The plugin watches for the announcement and
answers then, or after a second for a client that announced while configuring only. It never sends
a second secret: the mod can end up with no connection if one arrives while the first is starting.

## The set-camera packet is always intercepted

Calcite refuses to reload a plugin whose packet hooks change, so the hook can't depend on
`spectator_player_possession`.

## A socket that fails is tried again

After a reload the old listener may still hold the port for a moment, and the port may be taken by
another program. The plugin retries with a growing wait, up to a minute.

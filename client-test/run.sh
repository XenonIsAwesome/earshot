#!/usr/bin/env bash
# Runs two real Fabric clients with the Simple Voice Chat mod against a Calcite server with Earshot.
#
#   calx run --release tools/setup.calx
#   client-test/run.sh [--svc-jar <path>] [--compat-off]
#
# Needs JDK 25 (JAVA_HOME), PulseAudio, and xvfb-run. By default the mod is the release pinned in
# gradle.properties, which speaks compatibility 20, so the server has backwards_compatibility on.
# With --compat-off it's off, for a mod of the current compatibility version.
#
# The test server accepts Minecraft's EULA; the repository's owner has agreed to that for
# disposable test servers only. Nothing downloaded here is committed or uploaded.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work="$root/run/client"
calcite=${CALCITE:-$root/run/server/calcite/calcite}
svc_args=()
compat=true
while [ $# -gt 0 ]; do
    case "$1" in
        --svc-jar) svc_args=("-PsvcJar=$(realpath "$2")"); shift 2 ;;
        --compat-off) compat=false; shift ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
done

(cd "$root" && calx run --release tools/bundle.calx)
rm -rf "$work"
mkdir -p "$work/server/plugins/earshot"
cp "$root/run/earshot.calcite" "$work/server/plugins/"
echo "eula=true" > "$work/server/eula.txt"
printf '%s\n' server-ip=127.0.0.1 server-port=25996 online-mode=false level-type=minecraft:flat \
    gamemode=creative spawn-protection=0 spawn-monsters=false > "$work/server/server.properties"
printf '%s\n' heartbeat=false profile-upload=false auto-update=off > "$work/server/calcite.properties"
echo "backwards_compatibility = $compat" > "$work/server/plugins/earshot/config.toml"

# A virtual microphone that hears a tone, and a separate sink for what the games play, so neither
# client records the other's speakers.
pulseaudio --check || pulseaudio --start --exit-idle-time=-1
pactl load-module module-null-sink sink_name=tone > /dev/null
pactl load-module module-null-sink sink_name=speakers > /dev/null
pactl set-default-sink speakers
pactl set-default-source tone.monitor
sox -n -r 48000 -c 1 "$work/tone.wav" synth 10 sine 440 vol 0.8
( while true; do paplay --device=tone "$work/tone.wav" || sleep 1; done ) &
tone=$!

mkfifo "$work/console"
( cd "$work/server" && exec "$calcite" < "$work/console" > server.log 2>&1 ) &
server=$!
exec 3> "$work/console"
clients=()
cleanup() {
    # The clients are still running only if the script was cut short.
    for pid in "${clients[@]}"; do
        kill "$pid" 2> /dev/null || true
    done
    echo stop >&3 || true
    wait "$server" || true
    kill "$tone" 2> /dev/null || true
}
trap cleanup EXIT

for _ in $(seq 1 600); do
    grep -q "Voice chat is ready" "$work/server/server.log" 2> /dev/null && break
    sleep 0.5
done
grep -q "Voice chat is ready" "$work/server/server.log" || { cat "$work/server/server.log"; exit 1; }

# Both clients share Gradle's cache, so the game's files are fetched once before either starts. A
# download that fails part way is tried again.
prepare=$work/prepare
mkdir -p "$prepare"
cp -r "$root/client-test/"{build.gradle,settings.gradle,gradle.properties,gradlew,gradle,src} "$prepare/"
for attempt in 1 2 3; do
    (cd "$prepare" && ./gradlew --no-daemon -q "${svc_args[@]}" downloadAssets compileGametestJava) && break
    [ $attempt -lt 3 ] || exit 1
    sleep 10
done

# Each client builds and runs in a copy of the project, as two builds can't share one.
# Xvfb offers no GLX visual the game accepts, so SDL opens the window through EGL. Mesa draws in
# software.
export SDL_VIDEO_FORCE_EGL=1
for role in A B; do
    dir="$work/$role"
    mkdir -p "$dir/build/run/clientGameTest/config/voicechat"
    cp -r "$root/client-test/"{build.gradle,settings.gradle,gradle.properties,gradlew,gradle,src} "$dir/"
    printf '%s\n' config_version=2 onboarding_finished=true microphone_activation_type=VOICE voice_activation_threshold=-60.0 \
        muted=false disabled=false denoiser=false automatic_gain_control=false voice_activity_detection=false \
        > "$dir/build/run/clientGameTest/config/voicechat/voicechat-client.properties"
    # The mod unpacks its native libraries to the same paths under the temporary directory, so
    # two clients that start at once can crash each other (SIGBUS). Each gets its own.
    mkdir -p "$dir/tmp"
    ( cd "$dir" && JAVA_TOOL_OPTIONS="-Djava.io.tmpdir=$dir/tmp" exec timeout 900 xvfb-run -a -s "-screen 0 1280x720x24 +extension GLX +render" ./gradlew --no-daemon -Prole=$role "${svc_args[@]}" runClientGameTest > client.log 2>&1 ) &
    clients+=($!)
done

status=0
failed=()
for i in 0 1; do
    wait "${clients[$i]}" || { status=1; failed[$i]=1; }
done
i=0
for role in A B; do
    echo "--- client $role"
    grep -E "earshot-test|Voice|voicechat|ERROR|Exception|BUILD" "$work/$role/client.log" | tail -60 || true
    # A client that dies may say why in lines the filter above drops, or only in the JVM's report.
    if [ -n "${failed[$i]:-}" ]; then
        echo "--- client $role, the end of its whole log"
        tail -80 "$work/$role/client.log"
        find "$work/$role" -name 'hs_err_pid*.log' -exec head -60 {} \;
    fi
    i=$((i + 1))
done
echo "--- server"
grep -E "earshot|Player[AB]" "$work/server/server.log" || true
if grep -q "was disabled" "$work/server/server.log"; then status=1; fi
[ $status -eq 0 ] && echo "real-client test passed" || echo "real-client test FAILED"
exit $status

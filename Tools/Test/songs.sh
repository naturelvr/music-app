# Made-up songs with a known tempo and key, shaped like YouTube's audio: ftyp, moov with the full
# duration, sidx, then ~10 s pieces.
set -e
here=$(cd "$(dirname "$0")" && pwd); cd "$1"
make() { # name, beats a minute, root in Hz, third of the chord, music in s, whole length in s
  local T="(t-0.5)" B="(60/$2)"
  local e="between(t,0.5,0.5+$5)*(st(0,mod($T,$B));st(1,mod(floor($T/(4*$B)),4));st(2,$3*if(eq(ld(1),0),1,if(eq(ld(1),1),1.4983,if(eq(ld(1),2),1.6818,1.3348))));st(3,mod(floor($T/$B),4));"
  e+="if(eq(ld(3),0),0.5,0.36)*sin(2*PI*52*ld(0))*exp(-16*ld(0))"
  e+="+0.18*sin(2*PI*ld(2)/4*t)*exp(-2.5*ld(0))"
  e+="+0.05*(sin(2*PI*ld(2)*t)+sin(2*PI*ld(2)*if(eq(ld(1),2),1.1892,$4)*t)+sin(2*PI*ld(2)*1.4983*t))"
  e+="+gte(mod(ld(3),2),1)*0.2*(2*random(0)-1)*exp(-30*ld(0))+0.06*(2*random(1)-1)*exp(-90*mod($T,$B/2)))"
  e+="+0.004*sin(2*PI*$3*t)"
  ffmpeg -v error -y -f lavfi -i "aevalsrc='$e':s=44100:d=$6" -ac 2 -c:a aac -b:a 128k \
    -movflags +dash+global_sidx+skip_trailer -frag_duration 9984000 "$1.m4a"
  python3 "$here/patch.py" "$1.m4a" "$6" > /dev/null
}
make tune1 120 261.63 1.2599 92 100 &
make tune2 124 392.00 1.2599 92 100 &
make tune3 121 369.99 1.2599 92 100 &
make tune4 90 220.00 1.1892 90 100 &
wait
/bin/ls -l

# AudioReach topology for garnet

`garnet.m4` is the AudioReach topology source for the SM7435 garnet sound card
(`model = "Garnet"`, machine driver `sm7435`). It describes a single playback
path: `MultiMedia1` frontend -> `QUINARY_MI2S_RX` backend (LPI GPIO6-9, as downstream).

It uses the generic AudioReach building blocks from
https://github.com/linux-msm/audioreach-topology:

    git clone https://github.com/linux-msm/audioreach-topology /tmp/audioreach-topology
    m4 -I /tmp/audioreach-topology topology/garnet.m4 > /tmp/Garnet.conf
    alsatplg -c /tmp/Garnet.conf -o /tmp/Garnet-tplg.bin -v 1

The compiled binary is installed as `qcom/sm7435/Garnet-tplg.bin` and must be
available under `/lib/firmware` before the ASoC card binds (built-in machine
driver), so it is shipped both in `linux-firmware-garnet.tar.gz` (rootfs) and in
`initramfs-overlay/lib/firmware/qcom/sm7435/Garnet-tplg.bin` (early boot).

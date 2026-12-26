#!/vendor/bin/sh
# Create isolated point-to-point interface for Pi <-> Android SSH & X11
ip link add airgap0 type dummy 2>/dev/null || true
ip addr flush dev airgap0
ip addr add 10.200.0.2/24 dev airgap0
ip link set airgap0 up

# Ensure no default gateway exists on airgap0 (strictly local 10.200.0.0/24)
ip route del default dev airgap0 2>/dev/null || true

# Allow only SSH (22) and X11 display :0-:10 (6000-6010) on airgap0; drop everything else
iptables -F AIRGAP_IN 2>/dev/null || iptables -N AIRGAP_IN
iptables -F AIRGAP_OUT 2>/dev/null || iptables -N AIRGAP_OUT

iptables -D INPUT -i airgap0 -j AIRGAP_IN 2>/dev/null || true
iptables -D OUTPUT -o airgap0 -j AIRGAP_OUT 2>/dev/null || true
iptables -I INPUT 1 -i airgap0 -j AIRGAP_IN
iptables -I OUTPUT 1 -o airgap0 -j AIRGAP_OUT

# Inbound to Android: allow X11 TCP (6000:6010) and established SSH replies from Pi (10.200.0.1)
iptables -A AIRGAP_IN -s 10.200.0.1 -p tcp --dport 6000:6010 -j ACCEPT
iptables -A AIRGAP_IN -s 10.200.0.1 -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -A AIRGAP_IN -j DROP

# Outbound from Android: allow SSH (22) and X11 replies to Pi (10.200.0.1)
iptables -A AIRGAP_OUT -d 10.200.0.1 -p tcp --dport 22 -j ACCEPT
iptables -A AIRGAP_OUT -d 10.200.0.1 -p tcp --sport 6000:6010 -j ACCEPT
iptables -A AIRGAP_OUT -j DROP

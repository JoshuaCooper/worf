# Renders assets/worf-demo.gif and .mp4. Run on a cluster with WORF NOT installed:
#   KUBECONFIG=... OVERLAY=local vhs demo/worf.tape
Output assets/worf-demo.gif
Output assets/worf-demo.mp4

Set Shell bash
Set FontSize 16
Set Width 1200
Set Height 720
Set Padding 20
Set Theme "Dracula"
Set TypingSpeed 40ms
Set PlaybackSpeed 2.0
# Sleeps play at half length: Sleep 8s holds the screen ~4s.

Hide
Type "export PS1='$ ' OVERLAY=${OVERLAY:-local}; clear; cat assets/logo.txt" Enter
Show
Sleep 4s
Hide
Type "clear" Enter
Show

Type "# WORF: build container images from Wolfi + your own signed packages, in-cluster" Enter
Sleep 2s
Type "make install 2>&1 | grep -E '^==>|condition met|sha256'" Enter
Wait+Screen@6m /WORF installed/
Sleep 8s
Type "clear" Enter

Type "# Publish hello-worf 0.1.0, build an image that pins hello-worf@worf" Enter
Sleep 2s
Type "make demo" Enter
Wait+Screen@5m /digest sha256/
Sleep 8s

Type "# A patch ships: hello-worf 0.1.1. Rebuild the same spec." Enter
Sleep 2s
Type "make demo-patch" Enter
Wait+Screen@5m /after: /
Sleep 10s
Type "clear" Enter

Type "# Builds only reach packages through WORF; no internet" Enter
Sleep 2s
Type "make test" Enter
Wait+Screen@3m /direct-internet/
Sleep 10s

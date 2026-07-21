#pragma once

// Runtime debug toggles — flip from the serial console without reflashing:
//   pdbg1   enable verbose [PeerRx] per-frame tracing (totalLen/seq/idx/
//           declPayload/got/accept, plus msg/str/lastByte/head on Complete)
//   pdbg0   disable it
// Defined in main.cpp, initialised from PEER_RX_DEBUG_DEFAULT (config.h).
// The [!PeerRx] embedded-NUL canary is always on regardless of this flag.
extern bool gPeerRxDebug;

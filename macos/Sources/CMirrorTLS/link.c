// SwiftPM needs a source file here, and it does not notice a new libmirror_tls.a. scripts/build-tls.sh touches this
// file when the library changed, and then everything links again.
#include "mirror_tls.h"

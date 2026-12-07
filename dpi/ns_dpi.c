/* Optional C reference for CRC-32 (compile with +define+NS_USE_DPI).
 * Same algorithm as zlib/IEEE 802.3, one byte at a time. */
#include "svdpi.h"

unsigned int ns_crc32_byte(unsigned int crc, unsigned char d)
{
    crc ^= d;
    for (int i = 0; i < 8; i++)
        crc = (crc & 1u) ? (crc >> 1) ^ 0xEDB88320u : (crc >> 1);
    return crc;
}

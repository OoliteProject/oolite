/*	test_GlyphString.cpp
        Unit tests for oo::GlyphString() (src/Core/Entities/GlyphString.h), the
   load screen's economy and government glyphs
   (PlayerEntity::showCommanderShip()).

        Pins: the string is the one byte printf's %c wrote, the code's low eight
   bits, NUL included; codes a saved game can hold that do not fit in a char
   (government 128 and up, economy 152 and up, which makes (7 - economy) + 16
   negative or past 127) give a byte instead of std::format's format_error.
   Run: tests/run.sh unit
*/

#include <string>

#include "GlyphString.h"
#include "oo_test.hpp"

OO_TEST(aGlyphNumberGivesThatOneByte) {
  OO_CHECK(oo::GlyphString(0) == std::string(1, '\0'));
  OO_CHECK(oo::GlyphString(0).size() == 1);
  OO_CHECK(oo::GlyphString(23) == "\x17");
  OO_CHECK(oo::GlyphString(127) == "\x7F");
}

OO_TEST(aCodePastACharGivesItsLowByteAsPercentCDid) {
  OO_CHECK(oo::GlyphString(200) == "\xC8");      // government 200
  OO_CHECK(oo::GlyphString(255) == "\xFF");      // government 255
  OO_CHECK(oo::GlyphString(7 - 200 + 16) == "\x4F");  // economy 200: -177
  OO_CHECK(oo::GlyphString(7 - 255 + 16) == "\x18");  // economy 255: -232
}

OO_TEST_MAIN()

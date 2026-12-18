/*

GlyphString.h

The one-character string for a glyph number in the game's font, as the load
screen shows a saved system's economy and government.

Oolite
Copyright (C) 2004-2013 Giles C Williams and contributors

This program is free software; you can redistribute it and/or
modify it under the terms of the GNU General Public License
as published by the Free Software Foundation; either version 2
of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program; if not, write to the Free Software
Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston,
MA 02110-1301, USA.

*/

#pragma once

#include <string>

namespace oo {

// The byte printf's %c wrote for `code`: its low eight bits, 0 included (a
// one-byte "\0", not an empty string). Unlike std::format's {:c}, it never
// throws for a code that does not fit in a char, such as a corrupt saved game's
// economy or government.
inline std::string GlyphString(int code) {
  return std::string(1, static_cast<char>(static_cast<unsigned char>(code)));
}

}  // namespace oo

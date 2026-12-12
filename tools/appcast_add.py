#!/usr/bin/env python3
"""Adds one release to the top of the Mac appcast, site/public/mac/appcast.xml. Stdlib only.

    appcast_add.py <appcast> <version> <build> <minimum-macos> <url> <length> <ed-signature>

Refuses a build that the appcast already lists: Sparkle tells releases apart by sparkle:version alone.
Edits the text rather than reserializing, so the earlier items stay byte for byte as they were.
"""
import sys
import xml.etree.ElementTree as ET
from email.utils import formatdate
from xml.sax.saxutils import escape, quoteattr

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"


def main(path: str, version: str, build: str, minimum: str, url: str, length: str, signature: str) -> int:
    text = open(path, encoding="utf-8").read()
    listed = [node.text for node in ET.fromstring(text).iter(f"{{{SPARKLE}}}version")]
    if build in listed:
        print(f"appcast_add: {path} already lists build {build}; bump CURRENT_PROJECT_VERSION for WaoMac", file=sys.stderr)
        return 1
    item = f"""    <item>
      <title>{escape(version)}</title>
      <pubDate>{formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{escape(build)}</sparkle:version>
      <sparkle:shortVersionString>{escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{escape(minimum)}</sparkle:minimumSystemVersion>
      <enclosure url={quoteattr(url)} length={quoteattr(length)} type="application/octet-stream" sparkle:edSignature={quoteattr(signature)}/>
    </item>
"""
    at = text.find("    <item>")
    if at < 0:
        at = text.index("  </channel>")
    open(path, "w", encoding="utf-8").write(text[:at] + item + text[at:])
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 8:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    sys.exit(main(*sys.argv[1:]))

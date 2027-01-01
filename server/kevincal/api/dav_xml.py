"""Reads and writes the XML of WebDAV (RFC 4918) and CalDAV (RFC 4791)."""

import re
import xml.etree.ElementTree as ElementTree

DAV = "{DAV:}"
CALDAV = "{urn:ietf:params:xml:ns:caldav}"
CALENDAR_SERVER = "{http://calendarserver.org/ns/}"
APPLE = "{http://apple.com/ns/ical/}"

# XML has no way to write these, and an event from a file can have them.
FORBIDDEN_CHARACTERS = re.compile("[\x00-\x08\x0b\x0c\x0e-\x1f\ud800-\udfff\ufffe\uffff]")

# Some apps only understand these short names.
ElementTree.register_namespace("d", DAV.strip("{}"))
ElementTree.register_namespace("cal", CALDAV.strip("{}"))
ElementTree.register_namespace("cs", CALENDAR_SERVER.strip("{}"))
ElementTree.register_namespace("ic", APPLE.strip("{}"))


class UnreadableXml(ValueError):
    """The text is not XML that an app would send."""


class _SafeBuilder(ElementTree.TreeBuilder):
    """Refuses a DOCTYPE, with which a small text can grow without end."""

    def doctype(self, _name, _public_id, _system):
        raise UnreadableXml()


def read_xml(content):
    """Returns the root element of a request's body. Raises UnreadableXml."""
    parser = ElementTree.XMLParser(target=_SafeBuilder())
    try:
        parser.feed(content)
        return parser.close()
    except ElementTree.ParseError:
        raise UnreadableXml() from None


def write_xml(element):
    """Returns the bytes of an answer."""
    return ElementTree.tostring(element, encoding="utf-8", xml_declaration=True)


def make_element(tag, text=None, children=()):
    """Returns an element with a text or with other elements in it."""
    element = ElementTree.Element(tag)
    if text is not None:
        element.text = FORBIDDEN_CHARACTERS.sub("", text)
    element.extend(children)
    return element


def make_href(path):
    """Returns the element that holds an address."""
    return make_element(DAV + "href", path)


def list_asked_properties(request_element):
    """Returns the tags of the properties that an app asks for, or None for the
    usual ones."""
    if request_element is None:
        return None
    properties = request_element.find(DAV + "prop")
    if properties is None:
        return None
    return [element.tag for element in properties]


def write_properties(path, found_properties, asked_tags):
    """Returns the response element about one address.

    found_properties has the element of each property that it has, by tag."""
    if asked_tags is None:
        asked_tags = list(found_properties)
    found = [found_properties[tag] for tag in asked_tags if tag in found_properties]
    missing = [make_element(tag) for tag in asked_tags if tag not in found_properties]
    response = make_element(DAV + "response", children=[make_href(path)])
    if found or not missing:
        response.append(write_property_status("HTTP/1.1 200 OK", found))
    if missing:
        response.append(write_property_status("HTTP/1.1 404 Not Found", missing))
    return response


def write_property_status(status, properties):
    """Returns the element that says the same status about some properties."""
    return make_element(DAV + "propstat", children=[
        make_element(DAV + "prop", children=properties),
        make_element(DAV + "status", status),
    ])


def write_gone(path):
    """Returns the response element about an address that has nothing any more."""
    return make_element(DAV + "response", children=[
        make_href(path), make_element(DAV + "status", "HTTP/1.1 404 Not Found")])

"""Install the supplied integration in the manager's persistent Linux volumes."""
import grp
import os
from pathlib import Path
import tempfile
import xml.etree.ElementTree as ET

base = Path("/var/ossec")
source = Path("/opt/ai-soc")
gid = grp.getgrnam("wazuh").gr_gid
integration = base / "integrations/custom-ollama"
def replace_file(path, content, uid, group, mode):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        stage = Path(stream.name)
        try:
            stream.write(content)
            stream.flush()
            os.fchown(stream.fileno(), uid, group)
            os.fchmod(stream.fileno(), mode)
            os.replace(stage, path)
        finally:
            stage.unlink(missing_ok=True)


replace_file(integration, (source / integration.name).read_bytes(), 0, gid, 0o750)
fragment = ET.fromstring("<root>" + (source / "wazuh-config.xml").read_text() + "</root>")
desired = fragment.find("group")
rules = base / "etc/rules/local_rules.xml"
parser = ET.XMLParser(target=ET.TreeBuilder(insert_comments=True))
root = ET.fromstring("<root>" + rules.read_text() + "</root>", parser=parser)
group = root.find("group[@name='ai_summary,']")
if group is None:
    group = ET.SubElement(root, "group", desired.attrib)
changed = False
for rule in desired.findall("rule"):
    old = group.find(f"rule[@id='{rule.get('id')}']")
    if old is not None:
        if ET.tostring(old) == ET.tostring(rule):
            continue
        index = list(group).index(old)
        group.remove(old)
        group.insert(index, rule)
    else:
        group.append(rule)
    changed = True
if changed:
    content = (root.text or "") + "".join(ET.tostring(node, encoding="unicode") for node in root)
    st = rules.stat()
    replace_file(rules, content.encode(), st.st_uid, st.st_gid, st.st_mode & 0o777)

for filename in ("ai_summaries.log", "integrations.log"):
    path = base / "logs" / filename
    if not path.exists():
        path.touch()
    st = path.stat()
    if (st.st_uid, st.st_gid) != (0, gid):
        os.chown(path, 0, gid)
    if st.st_mode & 0o777 != 0o660:
        path.chmod(0o660)

"""Install the supplied integration in the manager's persistent Linux volumes."""
import grp
import os
from pathlib import Path
import shutil
import xml.etree.ElementTree as ET

base = Path("/var/ossec")
source = Path("/opt/ai-soc")
gid = grp.getgrnam("wazuh").gr_gid
integration = base / "integrations/custom-ollama"
shutil.copyfile(source / integration.name, integration)
os.chown(integration, 0, gid)
integration.chmod(0o750)

fragment = ET.fromstring("<root>" + (source / "wazuh-config.xml").read_text() + "</root>")
rule = fragment.find("group")
rules = base / "etc/rules/local_rules.xml"
existing = ET.fromstring("<root>" + rules.read_text() + "</root>")
if existing.find(".//rule[@id='100200']") is None:
    with rules.open("a") as stream:
        stream.write("\n" + ET.tostring(rule, encoding="unicode") + "\n")

for filename in ("ai_summaries.log", "integrations.log"):
    path = base / "logs" / filename
    path.touch(exist_ok=True)
    os.chown(path, 0, gid)
    path.chmod(0o660)

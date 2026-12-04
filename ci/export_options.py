"""Render FanSign export options using values supplied by the release job."""
import os
from pathlib import Path
import plistlib
import sys

data = plistlib.loads(Path(__file__).with_name("ExportOptions.plist").read_bytes())
data["teamID"] = os.environ["TEAM_ID"]
app_id = os.environ.get("APP_ID", "com.hgsldswk.fansign")
data["provisioningProfiles"] = {app_id: os.environ.get("APP_PROFILE", "FanSign AppStore")}
sys.stdout.buffer.write(plistlib.dumps(data))

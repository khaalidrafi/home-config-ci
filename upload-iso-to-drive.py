#!/usr/bin/env python3
"""Upload a single large lab artifact directly to Google Drive via the resumable API.

Streams 16 MiB chunks (a multiple of Google's 256 KiB requirement) into one
resumable session; transient errors retry the same session rather than
restarting the upload.  Before uploading, permanently deletes earlier
lab-usb-* files in the target folder so the 15 GB free-plan quota is not
exceeded.  Never grants public permissions.
"""
import json
import os
import sys
import time

from google.oauth2 import service_account
from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build
from googleapiclient.http import MediaFileUpload

SCOPES = ["https://www.googleapis.com/auth/drive.file"]
CHUNK_SIZE = 16 * 1024 * 1024


def make_credentials():
    sa_json = os.environ.get("GDRIVE_SERVICE_ACCOUNT_JSON")
    if sa_json:
        info = json.loads(sa_json)
        return service_account.Credentials.from_service_account_info(info, scopes=SCOPES)
    return Credentials(
        None,
        refresh_token=os.environ["GDRIVE_REFRESH_TOKEN"],
        client_id=os.environ["GDRIVE_CLIENT_ID"],
        client_secret=os.environ["GDRIVE_CLIENT_SECRET"],
        token_uri="https://oauth2.googleapis.com/token",
        scopes=SCOPES,
    )


def prune_previous(drive, folder):
    """Permanently delete earlier lab-usb artifacts; trash still counts on free Drive."""
    if not folder:
        return
    suffixes = (".iso", ".img", ".img.zst")
    page_token = None
    while True:
        response = drive.files().list(
            q=f"'{folder}' in parents and trashed = false",
            spaces="drive",
            fields="nextPageToken,files(id,name,size)",
            pageSize=100,
            pageToken=page_token,
        ).execute()
        for item in response.get("files", []):
            if item["name"].startswith("lab-usb-") and item["name"].endswith(suffixes):
                print(f"deleting previous: {item['name']} ({item.get('size', '?')} bytes)",
                      flush=True)
                drive.files().delete(fileId=item["id"]).execute()
                print(f"deleted_old={item['id']}", flush=True)
        page_token = response.get("nextPageToken")
        if not page_token:
            break


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: upload-iso-to-drive.py FILE")
    path = sys.argv[1]
    if not os.path.isfile(path):
        sys.exit(f"not a file: {path}")

    creds = make_credentials()
    drive = build("drive", "v3", credentials=creds, cache_discovery=False)
    size = os.path.getsize(path)
    name = os.environ.get("GDRIVE_FILE_NAME") or os.path.basename(path)
    metadata = {"name": name}
    folder = os.environ.get("GDRIVE_FOLDER_ID")
    if folder:
        metadata["parents"] = [folder]

    prune_previous(drive, folder)

    print(f"uploading {name} ({size} bytes) via resumable session", flush=True)
    media = MediaFileUpload(path, mimetype="application/octet-stream",
                            resumable=True, chunksize=CHUNK_SIZE)
    request = drive.files().create(body=metadata, media_body=media,
                                   fields="id,name,size,webViewLink")
    response = None
    last_progress = -1
    while response is None:
        try:
            status, response = request.next_chunk()
        except Exception as exc:  # transient network/5xx: retry same session
            print(f"chunk failed ({exc}); retrying in 5s", flush=True)
            time.sleep(5)
            continue
        if status:
            pct = int(status.progress() * 100)
            if pct != last_progress and (pct % 5 == 0 or pct == 100):
                print(f"progress: {pct}%", flush=True)
                last_progress = pct

    file_id = response["id"]
    # Never grant "anyone" / public permissions on lab images.  The file stays
    # private to the authorizing Google account (khaalidrafi@gmail.com).
    link = response.get("webViewLink", f"https://drive.google.com/file/d/{file_id}/view")

    transfer_to = os.environ.get("GDRIVE_TRANSFER_OWNERSHIP_TO")
    if transfer_to:
        drive.files().update(fileId=file_id,
                             transferOwnership=transfer_to,
                             fields="id").execute()

    print(f"drive_file_id={file_id}", flush=True)
    print(f"drive_link={link}", flush=True)
    print(f"verified_size={response.get('size')}", flush=True)
    if int(response.get("size") or -1) != size:
        sys.exit("ERROR: Drive reports a different size than the local ISO")


if __name__ == "__main__":
    main()

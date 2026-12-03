// Sample data for development on the computer: one row of each kind. On the device scan.ash
// overwrites this file on every run, and the launcher appends the session tag.
// Fields: dir - the code folder, dataDir - the Mesquite data folder named by id, boxDir - the
// localStorage folder, srcDir - what remove deletes in documents/: the launcher folder or, if the
// folder is shared, the launcher itself.
var SCAN_ERROR = "";
var APPS = [
  { "id": "com.lab126.store", "dir": "/var/local/mesquite/store", "kb": 2048, "files": 120, "date": "2020-05-12 10:00", "system": true, "self": false, "orphan": false, "data": false, "dataDir": "/var/local/mesquite/com.lab126.store", "dataKb": 64, "srcDir": "", "srcKb": 0 },
  { "id": "shared", "dir": "/var/local/mesquite/shared", "kb": 512, "files": 30, "date": "2020-05-12 10:00", "system": true, "self": false, "orphan": true, "data": false, "dataDir": "", "dataKb": 0, "srcDir": "", "srcKb": 0 },
  { "id": "io.github.dersergioni.template", "dir": "/var/local/mesquite/template", "kb": 16, "files": 5, "date": "2026-09-17 21:14", "system": false, "self": false, "orphan": false, "data": false, "dataDir": "/var/local/mesquite/io.github.dersergioni.template", "dataKb": 8, "srcDir": "/mnt/us/documents/template", "srcKb": 20, "boxDir": "/mnt/us/.active_content_sandbox/template", "boxKb": 8 },
  { "id": "com.example.notes", "dir": "/var/local/mesquite/notes", "kb": 12, "files": 4, "date": "2026-09-10 09:30", "system": false, "self": false, "orphan": false, "data": false, "dataDir": "", "dataKb": 0, "srcDir": "/mnt/us/documents/lab/notes.sh", "srcKb": 4 },
  { "id": "io.github.dersergioni.cleaner", "dir": "/var/local/mesquite/cleaner", "kb": 24, "files": 7, "date": "2026-09-17 21:20", "system": false, "self": true, "orphan": false, "data": false, "dataDir": "", "dataKb": 0, "srcDir": "", "srcKb": 0 },
  { "id": "notes_old", "dir": "/var/local/mesquite/notes_old", "kb": 12, "files": 4, "date": "2026-09-01 12:00", "system": false, "self": false, "orphan": true, "data": false, "dataDir": "", "dataKb": 0, "srcDir": "", "srcKb": 0 },
  { "id": "com.example.gone", "dir": "/var/local/mesquite/com.example.gone", "kb": 4, "files": 2, "date": "2026-08-20 18:00", "system": false, "self": false, "orphan": true, "data": true, "dataDir": "", "dataKb": 0, "srcDir": "", "srcKb": 0 },
  null
];
var SCAN_OK = 1;
var SESSION = "0";

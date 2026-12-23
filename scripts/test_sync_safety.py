#!/usr/bin/env python3
"""Compile the actual revision store and planner Codable models; never touch app containers."""
from pathlib import Path
import subprocess
import tempfile
import argparse

parser = argparse.ArgumentParser()
parser.add_argument('--fixture-dir', type=Path)
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
models = root / 'TaskManager' / 'Models'
sources = [
    models / 'TaskItem.swift',
    models / 'CustomTaskTab.swift',
    models / 'PlannerState.swift',
    models / 'PlannerBackup.swift',
    models / 'TaskListScope.swift',
    root / 'TaskManager' / 'PlannerBackupDocument.swift',
    root / 'PlannerSyncStore.swift',
]

with tempfile.TemporaryDirectory(prefix='planner-sync-safety-') as folder:
    folder = Path(folder)
    # The tests compare opaque drawing bytes, so keep the PencilKit rendering stub.
    drawing_stub = folder / 'PKDrawing.swift'
    drawing_stub.write_text(
        'import Foundation\n'
        'struct PKDrawing {\n'
        '    var strokes: [Int] = []\n'
        '    init(data: Data) throws {}\n'
        '}\n'
    )
    case_file = 'MakeSyncFixture.swift' if args.fixture_dir else 'PlannerSyncSafety.swift'
    main = folder / 'main.swift'
    main.write_text((root / 'tests' / case_file).read_text())
    binary = folder / 'sync-safety'
    subprocess.run(
        ['swiftc', '-D', 'PLANNER_SYNC_SAFETY_TESTS',
         *map(str, sources), str(drawing_stub), str(main), '-o', str(binary)],
        check=True,
    )
    command = [str(binary)]
    if args.fixture_dir:
        command.append(str(args.fixture_dir.resolve()))
    subprocess.run(command, check=True)

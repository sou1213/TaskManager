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
source = (root / 'ContentView.swift').read_text()
models = source[source.index('struct TaskItem:'):source.index('private extension UTType')]
models += source[source.index('struct PlannerState:'):source.index('enum Period:')]
# Only PencilKit rendering is stubbed: the tests compare opaque drawing bytes, not recognition/rendering.
models = 'import Foundation\nimport SwiftUI\nimport UniformTypeIdentifiers\nstruct PKDrawing { var strokes: [Int] = []; init(data: Data) throws {} }\n' + models
with tempfile.TemporaryDirectory(prefix='planner-sync-safety-') as folder:
    folder = Path(folder)
    (folder / 'Models.swift').write_text(models)
    case_file = 'MakeSyncFixture.swift' if args.fixture_dir else 'PlannerSyncSafety.swift'
    (folder / 'main.swift').write_text((root / 'tests' / case_file).read_text())
    binary = folder / 'sync-safety'
    subprocess.run(['swiftc', str(folder / 'Models.swift'), str(root / 'PlannerSyncStore.swift'),
                    str(folder / 'main.swift'), '-o', str(binary)], check=True)
    command = [str(binary)]
    if args.fixture_dir:
        command.append(str(args.fixture_dir.resolve()))
    subprocess.run(command, check=True)

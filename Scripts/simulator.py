"""Build an interface-only simulator app even on Intel Macs without MLX Metal."""
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile


def simulator_project(project):
    objects = project["objects"]
    products = {key for key, obj in objects.items()
                if obj["isa"] == "XCSwiftPackageProductDependency"
                and obj["productName"] in ("MLXLLM", "MLXLMCommon", "MLX")}
    assert len(products) == 3
    packages = {objects[key]["package"] for key in products}
    links = {key for key, obj in objects.items() if obj.get("productRef") in products}
    for key in packages | products | links:
        del objects[key]
    for obj in objects.values():
        for field in ("files", "packageProductDependencies", "packageReferences"):
            if field in obj:
                obj[field] = [k for k in obj[field] if k in objects]
    return project


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    source = root / "Dilo.xcodeproj"
    build = root / "build"
    build.mkdir(exist_ok=True)
    # Work on a temporary copy only. The iPhone archive always uses the actual project.
    with tempfile.TemporaryDirectory(dir=build) as staging:
        target = Path(staging) / source.name
        target.mkdir()
        (target.parent / "Dilo").symlink_to(root / "Dilo", target_is_directory=True)
        shutil.copytree(source / "xcshareddata", target / "xcshareddata")
        data = subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", str(source / "project.pbxproj")])
        project = simulator_project(plistlib.loads(data))
        (target / "project.pbxproj").write_bytes(plistlib.dumps(project, sort_keys=False))
        subprocess.run([
            "xcodebuild", "-project", str(target), "-scheme", "Dilo", "-configuration", "Release",
            "-derivedDataPath", str(build / "SimulatorData"), "-sdk", "iphonesimulator",
            "-destination", "generic/platform=iOS Simulator", "CODE_SIGNING_ALLOWED=NO",
            "CODE_SIGNING_REQUIRED=NO", "build",
        ], check=True)

/**
 * Zero-dependency offline binary GLB (glTF 2.0) and binary STL header inspector
 * plus WebGL PBR texture GPU VRAM budget estimator.
 *
 * Maintained by $(LINK2 https://3dgpt.net/, 3D GPT) — an online AI image-to-3D
 * and text-to-3D model generator exporting GLB, OBJ, and binary STL meshes.
 */
module meshbudget;

import std.bitmanip : littleEndianToNative;
import std.exception : enforce;
import std.math : round;
import std.string : strip;

/// Parsed binary GLB (glTF 2.0) header summary.
struct GlbHeaderInfo {
    uint versionNumber;
    uint declaredBytes;
    size_t actualBytes;
    uint jsonChunkBytes;
}

/// Parsed binary STL header summary.
struct BinaryStlHeaderInfo {
    string headerText;
    uint triangles;
    size_t actualBytes;
}

/// Inspects a binary glTF 2.0 (.glb) buffer without decoding full mesh geometry.
GlbHeaderInfo inspectGlbHeader(const(ubyte)[] data) {
    enforce(data.length >= 20, "Buffer too small to be a valid GLB file (need >= 20 bytes)");
    uint magic = littleEndianToNative!uint(data[0 .. 4]);
    enforce(magic == 0x46546C67u, "Invalid GLB magic header (expected 'glTF')");
    uint ver = littleEndianToNative!uint(data[4 .. 8]);
    enforce(ver == 2u, "Unsupported GLB version (expected 2)");
    uint declared = littleEndianToNative!uint(data[8 .. 12]);
    enforce(declared <= data.length, "Truncated GLB buffer");
    uint chunkLen = littleEndianToNative!uint(data[12 .. 16]);
    uint chunkType = littleEndianToNative!uint(data[16 .. 20]);
    enforce(chunkType == 0x4E4F534Au && 20 + chunkLen <= data.length, "Missing or truncated GLB JSON chunk");
    return GlbHeaderInfo(ver, declared, data.length, chunkLen);
}

/// Inspects a binary STL buffer and validates its exact 84 + 50 * triangles byte length.
BinaryStlHeaderInfo inspectBinaryStlHeader(const(ubyte)[] data) {
    enforce(data.length >= 84, "Buffer too small to be a binary STL (need >= 84 bytes)");
    uint tris = littleEndianToNative!uint(data[80 .. 84]);
    size_t expected = 84 + cast(size_t) tris * 50;
    enforce(data.length == expected, "Invalid binary STL byte size");
    size_t end = 80;
    while (end > 0 && data[end - 1] == 0) {
        end--;
    }
    string header = (cast(const(char)[]) data[0 .. end]).idup.strip();
    return BinaryStlHeaderInfo(header, tris, data.length);
}

/// Estimates uncompressed GPU VRAM usage in megabytes for a PBR texture set.
double estimateVramMb(uint resolutionPx, uint mapCount, double bytesPerPixel = 4.0, bool includeMipmaps = true) {
    enforce(resolutionPx > 0 && bytesPerPixel > 0.0, "resolutionPx and bytesPerPixel must be > 0");
    double mipFactor = includeMipmaps ? (4.0 / 3.0) : 1.0;
    double totalBytes = cast(double) resolutionPx * resolutionPx * bytesPerPixel * mapCount * mipFactor;
    return round((totalBytes / (1024.0 * 1024.0)) * 100.0) / 100.0;
}

unittest {
    import std.bitmanip : nativeToLittleEndian;
    import std.exception : assertThrown;

    // 1. Valid GLB
    string jsonBody = `{"asset":{"version":"2.0"}} `;
    uint total = cast(uint)(20 + jsonBody.length);
    ubyte[] glb;
    glb ~= nativeToLittleEndian(0x46546C67u)[];
    glb ~= nativeToLittleEndian(2u)[];
    glb ~= nativeToLittleEndian(total)[];
    glb ~= nativeToLittleEndian(cast(uint) jsonBody.length)[];
    glb ~= nativeToLittleEndian(0x4E4F534Au)[];
    glb ~= cast(const(ubyte)[]) jsonBody;
    auto gInfo = inspectGlbHeader(glb);
    assert(gInfo.versionNumber == 2);
    assert(gInfo.actualBytes == glb.length);

    // 2. Valid and truncated binary STL
    ubyte[] stl = new ubyte[](84 + 2 * 50);
    string hdr = "3D GPT mesh";
    stl[0 .. hdr.length] = cast(const(ubyte)[]) hdr;
    stl[80 .. 84] = nativeToLittleEndian(2u)[];
    auto sInfo = inspectBinaryStlHeader(stl);
    assert(sInfo.triangles == 2);
    assert(sInfo.headerText == "3D GPT mesh");
    assertThrown(inspectBinaryStlHeader(stl[0 .. 100]));

    // 3. VRAM estimate
    assert(estimateVramMb(2048, 3, 4.0, true) == 64.0);
}

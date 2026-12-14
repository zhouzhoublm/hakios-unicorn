#!/usr/bin/env python3
"""Make UEFIReader tolerate two DXE modules with the same name.

    patch-uefireader.py <path to UEFI.cs>

The tool throws "File Conflict Detected" when a volume carries two modules of the same name, which
this phone's firmware does -- and it throws after having written part of the tree, so the sweep stops
early. The replacement keeps both: the second gets _2, the third _3, and the .inf names the file
that was actually written.
"""
import sys

path = sys.argv[1]
with open(path, encoding='utf-8-sig') as f:
    s = f.read()

old_tail = """                        if (File.Exists(Path.Combine(combinedPath, outputFileName)))
                        {
                            throw new Exception("File Conflict Detected");
                        }"""
new_tail = """                        // Two modules of the same name in one volume are legal; keep both rather
                        // than stopping the sweep (the .inf below names the file we write).
                        if (File.Exists(Path.Combine(combinedPath, outputFileName)))
                        {
                            for (int n = 2; ; n++)
                            {
                                string candidate = $"{moduleName}_{n}.{extension}";
                                if (!File.Exists(Path.Combine(combinedPath, candidate)))
                                {
                                    outputFileName = candidate;
                                    break;
                                }
                            }
                        }"""

if new_tail in s:
    print('already patched')
    sys.exit(0)

# the .inf line is written before the existence check, so it has to move after it
old_block = """                        infoutput += $"\\r\\n   {type}|{outputFileName}|*";

                        if (File.Exists(Path.Combine(combinedPath, outputFileName)))
                        {
                            throw new Exception("File Conflict Detected");
                        }
                        File.WriteAllBytes(Path.Combine(combinedPath, outputFileName), item.DecompressedImage);"""
new_block = """                        if (File.Exists(Path.Combine(combinedPath, outputFileName)))
                        {
                            for (int n = 2; ; n++)
                            {
                                string candidate = $"{moduleName}_{n}.{extension}";
                                if (!File.Exists(Path.Combine(combinedPath, candidate)))
                                {
                                    outputFileName = candidate;
                                    break;
                                }
                            }
                        }
                        infoutput += $"\\r\\n   {type}|{outputFileName}|*";
                        File.WriteAllBytes(Path.Combine(combinedPath, outputFileName), item.DecompressedImage);"""

if old_block in s:
    s = s.replace(old_block, new_block, 1)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(s)
    print('patched: the .inf is written after the rename')
elif old_tail in s:
    s = s.replace(old_tail, new_tail, 1)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(s)
    print('patched: the throw is replaced by a rename')
else:
    sys.exit('neither pattern found; the tool has changed')

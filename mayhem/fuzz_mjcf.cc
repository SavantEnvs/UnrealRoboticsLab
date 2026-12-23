// libFuzzer harness for MuJoCo's MJCF loader, the code URLab's importer feeds with user models
// (XML parser, <include> resolution, defaults, tendon/muscle/actuator/mesh compilation).
//
// Input framing: <main model XML> NUL <include fragment> NUL <asset blob>. XML text cannot contain
// NUL, so the split needs no repair of the input. The three parts are put in an in-memory mjVFS as
// "model.xml", "inc.xml" (also "a.xml"/"b.xml", to be named by <include file=...>) and the blob as
// "m.stl"/"m.obj"/"m.msh"/"m.png"/"m.skn" (for mesh/hfield/texture/skin file= attributes).
// Each input builds and frees its own VFS/model/data; no state survives between inputs.
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>

#include <mujoco/mujoco.h>

static void quiet_warning(const char*) {}

extern "C" int LLVMFuzzerInitialize(int*, char***) {
  mju_user_warning = quiet_warning;  // MuJoCo warnings go to stderr; keep fuzz logs readable
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  const uint8_t* end = data + size;
  const uint8_t* n1 = static_cast<const uint8_t*>(memchr(data, 0, end - data));
  const uint8_t* inc = n1 ? n1 + 1 : end;
  const uint8_t* n2 = n1 ? static_cast<const uint8_t*>(memchr(inc, 0, end - inc)) : nullptr;
  const uint8_t* blob = n2 ? n2 + 1 : end;
  const uint8_t* main_end = n1 ? n1 : end;
  const uint8_t* inc_end = n2 ? n2 : end;

  mjVFS vfs;
  mj_defaultVFS(&vfs);
  mj_addBufferVFS(&vfs, "model.xml", data, (int)(main_end - data));
  const char* inc_names[] = {"inc.xml", "a.xml", "b.xml"};
  for (const char* nm : inc_names) mj_addBufferVFS(&vfs, nm, inc, (int)(inc_end - inc));
  const char* blob_names[] = {"m.stl", "m.obj", "m.msh", "m.png", "m.skn"};
  for (const char* nm : blob_names) mj_addBufferVFS(&vfs, nm, blob, (int)(end - blob));

  char error[1000] = "";
  mjModel* m = mj_loadXML("model.xml", &vfs, error, sizeof(error));
  if (!m) {
    mj_deleteVFS(&vfs);
    return -1;  // the library rejected the model
  }
  mjData* d = mj_makeData(m);
  if (d) {
    for (int i = 0; i < 3; i++) mj_step(m, d);
    mj_deleteData(d);
  }
  mj_deleteModel(m);
  mj_deleteVFS(&vfs);
  return 0;
}

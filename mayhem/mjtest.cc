// Functional oracle: loads an MJCF with an <include>, a tendon and a muscle through MuJoCo's loader
// and prints the compiled model's counts and a simulated free-fall height. test.sh asserts them.
#include <cstdio>
#include <mujoco/mujoco.h>

int main(int argc, char** argv) {
  if (argc < 2) return 2;
  char err[1000] = "";
  mjModel* m = mj_loadXML(argv[1], nullptr, err, sizeof(err));
  if (!m) { printf("LOADFAIL %s\n", err); return 1; }
  mjData* d = mj_makeData(m);
  for (int i = 0; i < 500; i++) mj_step(m, d);
  int box = mj_name2id(m, mjOBJ_BODY, "box");
  printf("nbody=%ld njnt=%ld ntendon=%ld nu=%ld nsite=%ld\n", (long)m->nbody, (long)m->njnt, (long)m->ntendon, (long)m->nu, (long)m->nsite);
  printf("box_z=%.3f\n", d->xpos[3 * box + 2]);
  printf("time=%.3f\n", d->time);
  mj_deleteData(d);
  mj_deleteModel(m);
  return 0;
}

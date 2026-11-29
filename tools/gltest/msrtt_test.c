// EXT_multisampled_render_to_texture correctness test (headless, EGL pbuffer + GLES 3).
// Build: tools/gltest/build.sh ; run on the device: /data/local/tmp/msrtt_test [samples]
//
// Checks, for an RGBA8 texture attached with glFramebufferTexture2DMultisampleEXT:
//   A  resolve: after drawing a red triangle with a diagonal edge and reading back, pixels away from
//      the edge are exactly red/black and edge pixels have intermediate values (anti-aliasing happened)
//   B  restore: flush (forces resolve + discard), then draw a green rectangle elsewhere; the red
//      triangle must still be there unchanged (multisample buffer re-initialised from the texture)
//   C  clear + partial draw after a flush, read back twice: stable results
//   D  texture sampled after MSRTT rendering shows the resolved image (sampling path)
// Prints PASS/FAIL per check and exits 0 only if everything passes. Without the extension it says so.
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define W 128
#define H 128

static PFNGLFRAMEBUFFERTEXTURE2DMULTISAMPLEEXTPROC FramebufferTexture2DMultisampleEXT;
static GLuint prog, tprog, vbo;
static int fails;

static void check(const char *name, int ok, const char *detail) {
  printf("%-44s %s %s\n", name, ok ? "PASS" : "FAIL", detail ? detail : "");
  if (!ok) fails++;
}

static GLuint shader(GLenum t, const char *src) {
  GLuint s = glCreateShader(t);
  glShaderSource(s, 1, &src, NULL);
  glCompileShader(s);
  GLint ok; glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
  if (!ok) { char log[512]; glGetShaderInfoLog(s, 512, NULL, log); fprintf(stderr, "shader: %s\n", log); exit(2); }
  return s;
}

static GLuint program(const char *vs, const char *fs) {
  GLuint p = glCreateProgram();
  glAttachShader(p, shader(GL_VERTEX_SHADER, vs));
  glAttachShader(p, shader(GL_FRAGMENT_SHADER, fs));
  glBindAttribLocation(p, 0, "pos");
  glLinkProgram(p);
  return p;
}

static void draw(const float *xy, int n, float r, float g, float b) {
  glUseProgram(prog);
  glUniform4f(glGetUniformLocation(prog, "col"), r, g, b, 1);
  glBindBuffer(GL_ARRAY_BUFFER, vbo);
  glBufferData(GL_ARRAY_BUFFER, n * 2 * sizeof(float), xy, GL_STREAM_DRAW);
  glEnableVertexAttribArray(0);
  glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, 0);
  glDrawArrays(GL_TRIANGLES, 0, n);
}

static void readback(unsigned char *px) {
  glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, px);
}

/* the red triangle covers the lower-right half of the left half: edge = diagonal x == y (x < W/2) */
static const float tri[] = {-1, -1, 0, -1, 0, 0};
/* green rectangle in the right half, top */
static const float rect[] = {0.2f, 0.2f, 0.9f, 0.2f, 0.9f, 0.9f, 0.2f, 0.2f, 0.9f, 0.9f, 0.2f, 0.9f};

static int px_is(const unsigned char *p, int r, int g, int b) {
  return abs(p[0] - r) <= 2 && abs(p[1] - g) <= 2 && abs(p[2] - b) <= 2;
}

/* analyse the triangle region: count exact-inside, exact-outside, intermediate edge, garbage pixels */
static void tri_stats(const unsigned char *px, int *inside, int *outside, int *edge, int *bad) {
  *inside = *outside = *edge = *bad = 0;
  for (int y = 2; y < H / 2 - 2; y++)
    for (int x = 2; x < W / 2 - 2; x++) {
      const unsigned char *p = px + 4 * (y * W + x);
      int d = x - y; /* >0: below the diagonal = inside the triangle */
      if (p[1] > 2 || p[2] > 2) { (*bad)++; continue; } /* only red channel may be set */
      if (d > 1) { if (p[0] >= 253) (*inside)++; else (*bad)++; }
      else if (d < -1) { if (p[0] <= 2) (*outside)++; else (*bad)++; }
      else if (p[0] > 2 && p[0] < 253) (*edge)++;
    }
}

static int run(int samples) {
  char d[160];
  unsigned char *px = malloc(W * H * 4), *px2 = malloc(W * H * 4);
  GLuint tex, fbo, rb;
  glGenTextures(1, &tex);
  glBindTexture(GL_TEXTURE_2D, tex);
  glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, W, H);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glBindTexture(GL_TEXTURE_2D, 0);
  glGenFramebuffers(1, &fbo);
  glBindFramebuffer(GL_FRAMEBUFFER, fbo);
  if (samples > 0)
    FramebufferTexture2DMultisampleEXT(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0, samples);
  else
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
  GLint got = 0;
  if (samples > 0)
    glGetFramebufferAttachmentParameteriv(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, 0x8D6C /* FRAMEBUFFER_ATTACHMENT_TEXTURE_SAMPLES_EXT */, &got);
  /* a multisampled depth/stencil renderbuffer as Impeller attaches it (RenderbufferStorageMultisampleEXT) */
  glGenRenderbuffers(1, &rb);
  glBindRenderbuffer(GL_RENDERBUFFER, rb);
  if (samples > 0) {
    PFNGLRENDERBUFFERSTORAGEMULTISAMPLEEXTPROC RSM =
        (PFNGLRENDERBUFFERSTORAGEMULTISAMPLEEXTPROC)eglGetProcAddress("glRenderbufferStorageMultisampleEXT");
    RSM(GL_RENDERBUFFER, samples, GL_DEPTH24_STENCIL8, W, H);
  } else {
    glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8, W, H);
  }
  glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, rb);
  GLenum st = glCheckFramebufferStatus(GL_FRAMEBUFFER);
  printf("\n== samples requested %d, TEXTURE_SAMPLES_EXT %d, fbo status 0x%x\n", samples, got, st);
  if (st != GL_FRAMEBUFFER_COMPLETE) { check("framebuffer complete", 0, NULL); return 1; }
  glViewport(0, 0, W, H);

  /* A: draw + resolve */
  glClearColor(0, 0, 0, 1);
  glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
  draw(tri, 3, 1, 0, 0);
  readback(px);
  int in, out, edge, bad;
  tri_stats(px, &in, &out, &edge, &bad);
  snprintf(d, sizeof d, "(inside %d, outside %d, edge %d, wrong %d)", in, out, edge, bad);
  check("A resolve: triangle exact, no wrong pixels", bad == 0 && in > 500 && out > 500, d);
  if (samples > 1) check("A anti-aliasing: intermediate edge pixels", edge >= 20, d);
  else check("A no MSAA: no intermediate edge pixels", edge == 0, d);

  /* B: flush, then draw elsewhere: triangle must survive unchanged (restore from the texture) */
  glFinish();
  draw(rect, 6, 0, 1, 0);
  readback(px2);
  int changed = 0;
  for (int y = 0; y < H / 2; y++)
    for (int x = 0; x < W / 2; x++)
      if (memcmp(px + 4 * (y * W + x), px2 + 4 * (y * W + x), 4)) changed++;
  int green_ok = px_is(px2 + 4 * ((H * 3 / 4) * W + W * 3 / 4), 0, 255, 0);
  snprintf(d, sizeof d, "(triangle pixels changed %d, green %s)", changed, green_ok ? "ok" : "MISSING");
  check("B restore: triangle unchanged after flush + draw", changed == 0 && green_ok, d);

  /* B2: draw over the edge again after the flush: edge must stay sane (restore replicated samples) */
  glFinish();
  draw(tri, 3, 1, 0, 0);
  readback(px2);
  tri_stats(px2, &in, &out, &edge, &bad);
  snprintf(d, sizeof d, "(inside %d, outside %d, edge %d, wrong %d)", in, out, edge, bad);
  check("B2 redraw after flush: no wrong pixels", bad == 0, d);

  /* C: stability */
  readback(px);
  readback(px2);
  check("C two readbacks identical", memcmp(px, px2, W * H * 4) == 0, NULL);

  /* D: sample the texture into a plain 1x FBO and compare with the readback */
  GLuint tex2, fbo2;
  glGenTextures(1, &tex2);
  glBindTexture(GL_TEXTURE_2D, tex2);
  glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, W, H);
  glGenFramebuffers(1, &fbo2);
  glBindFramebuffer(GL_FRAMEBUFFER, fbo2);
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex2, 0);
  glViewport(0, 0, W, H);
  glUseProgram(tprog);
  glActiveTexture(GL_TEXTURE0);
  glBindTexture(GL_TEXTURE_2D, tex);
  glUniform1i(glGetUniformLocation(tprog, "t"), 0);
  static const float full[] = {-1, -1, 1, -1, 1, 1, -1, -1, 1, 1, -1, 1};
  glBindBuffer(GL_ARRAY_BUFFER, vbo);
  glBufferData(GL_ARRAY_BUFFER, sizeof full, full, GL_STREAM_DRAW);
  glEnableVertexAttribArray(0);
  glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, 0);
  glDrawArrays(GL_TRIANGLES, 0, 6);
  unsigned char *px3 = malloc(W * H * 4);
  readback(px3);
  int diff = 0;
  for (int i = 0; i < W * H * 4; i++) if (abs(px3[i] - px[i]) > 1) diff++;
  snprintf(d, sizeof d, "(differing bytes %d)", diff);
  check("D sampled texture == readback", diff == 0, d);
  glBindFramebuffer(GL_FRAMEBUFFER, 0);
  glDeleteFramebuffers(1, &fbo); glDeleteFramebuffers(1, &fbo2);
  glDeleteTextures(1, &tex); glDeleteTextures(1, &tex2); glDeleteRenderbuffers(1, &rb);
  free(px); free(px2); free(px3);
  return 0;
}

int main(int argc, char **argv) {
  EGLDisplay dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
  eglInitialize(dpy, NULL, NULL);
  EGLint ca[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
                 EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE};
  EGLConfig cfg; EGLint n;
  if (!eglChooseConfig(dpy, ca, &cfg, 1, &n) || n < 1) { fprintf(stderr, "no config\n"); return 2; }
  EGLint pa[] = {EGL_WIDTH, 16, EGL_HEIGHT, 16, EGL_NONE};
  EGLSurface s = eglCreatePbufferSurface(dpy, cfg, pa);
  EGLint xa[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
  EGLContext c = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, xa);
  eglMakeCurrent(dpy, s, s, c);
  printf("GL_RENDERER %s\nGL_VERSION %s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));
  GLint maxs = 0; glGetIntegerv(GL_MAX_SAMPLES, &maxs);
  const char *ext = (const char *)glGetString(GL_EXTENSIONS);
  char *pad = malloc(strlen(ext) + 3);
  sprintf(pad, " %s ", ext);
  int has = strstr(pad, " GL_EXT_multisampled_render_to_texture ") != NULL;
  int has2 = strstr(ext, "GL_EXT_multisampled_render_to_texture2") != NULL;
  printf("GL_MAX_SAMPLES %d, EXT_multisampled_render_to_texture %s, ..._texture2 %s\n", maxs, has ? "yes" : "no", has2 ? "yes" : "no");

  prog = program("#version 300 es\nin vec2 pos; void main(){ gl_Position = vec4(pos, 0.0, 1.0); }",
                 "#version 300 es\nprecision mediump float; uniform vec4 col; out vec4 o; void main(){ o = col; }");
  tprog = program("#version 300 es\nin vec2 pos; out vec2 uv; void main(){ uv = pos * 0.5 + 0.5; gl_Position = vec4(pos, 0.0, 1.0); }",
                  "#version 300 es\nprecision mediump float; uniform sampler2D t; in vec2 uv; out vec4 o; void main(){ o = texelFetch(t, ivec2(gl_FragCoord.xy), 0); }");
  glGenBuffers(1, &vbo);

  run(0); /* reference without MSAA */
  if (!has) {
    printf("\nEXT_multisampled_render_to_texture not exposed: MSRTT checks skipped\n");
  } else {
    FramebufferTexture2DMultisampleEXT =
        (PFNGLFRAMEBUFFERTEXTURE2DMULTISAMPLEEXTPROC)eglGetProcAddress("glFramebufferTexture2DMultisampleEXT");
    int samples = argc > 1 ? atoi(argv[1]) : 4;
    run(samples);
  }
  GLenum e = glGetError();
  if (e) { printf("glGetError 0x%x\n", e); fails++; }
  printf("\nRESULT %s (%d failed)\n", fails ? "FAIL" : "PASS", fails);
  return fails ? 1 : 0;
}

#include <pthread.h>
#include <iconv.h>
#include <zlib.h>
#include <string>

static void *worker(void *arg) { return arg; }

int main() {
    std::string message("MINGW64 static-link check");
    pthread_t thread;
    if (pthread_create(&thread, nullptr, worker, nullptr) != 0) return 1;
    if (pthread_join(thread, nullptr) != 0) return 2;

    iconv_t cd = iconv_open("UTF-8", "UTF-8");
    if (cd == (iconv_t)-1) return 3;
    iconv_close(cd);

    unsigned char compressed[256];
    uLongf compressed_size = sizeof(compressed);
    int zret = compress(compressed, &compressed_size,
                        reinterpret_cast<const Bytef *>(message.data()),
                        static_cast<uLong>(message.size()));
    if (zret != Z_OK) return 4;
    return 0;
}

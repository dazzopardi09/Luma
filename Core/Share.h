#include <stdint.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <errno.h>
#include <unistd.h>
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>
static struct smb2_context *connectReadOnly(const char *server, const char *share, const char *user, const char *password) {
    struct smb2_context *c=smb2_init_context();
    if (!c) return NULL;
    smb2_set_timeout(c,12);
    smb2_set_user(c,user);
    smb2_set_password(c,password);
    if (smb2_connect_share(c,server,share,user)<0) {
        smb2_destroy_context(c);
        return NULL;
    }
    return c;
}

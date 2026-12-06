import io, sys, urllib.request, zipfile
class HttpFile(io.RawIOBase):
    def __init__(self, url):
        self.url = url; self.pos = 0
        req = urllib.request.Request(url, headers={"Range": "bytes=0-0", "User-Agent": "curl/8"})
        with urllib.request.urlopen(req, timeout=60) as r:
            self.size = int(r.headers["Content-Range"].split("/")[1])
    def seekable(self): return True
    def readable(self): return True
    def tell(self): return self.pos
    def seek(self, off, whence=0):
        self.pos = off if whence == 0 else (self.pos + off if whence == 1 else self.size + off)
        return self.pos
    def readinto(self, b):
        n = len(b)
        if self.pos >= self.size or n == 0: return 0
        end = min(self.pos + n, self.size) - 1
        req = urllib.request.Request(self.url, headers={"Range": f"bytes={self.pos}-{end}", "User-Agent": "curl/8"})
        with urllib.request.urlopen(req, timeout=120) as r: data = r.read()
        b[:len(data)] = data; self.pos += len(data); return len(data)
if __name__ == "__main__":
    z = zipfile.ZipFile(io.BufferedReader(HttpFile(sys.argv[1]), buffer_size=1<<20))
    for i in z.infolist(): print(i.file_size, i.compress_size, i.filename)

def extract(url, pattern, dest):
    import re
    z = zipfile.ZipFile(io.BufferedReader(HttpFile(url), buffer_size=1<<22))
    for i in z.infolist():
        if re.search(pattern, i.filename): z.extract(i, dest)

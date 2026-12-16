import os,pty,sys,time,select,fcntl,termios,struct,signal,re
# usage: drive.py <log> <done-file> <message|-> <cwd> argv...
log,done,msg,cwd,*argv=sys.argv[1:]
pid,fd=pty.fork()
if pid==0:
    fcntl.ioctl(0,termios.TIOCSWINSZ,struct.pack('HHHH',50,200,0,0))
    os.chdir(cwd); os.execvp(argv[0],argv)
out=open(log,'wb')
def drain(s,until=None):
    end=time.time()+s
    while time.time()<end:
        r,_,_=select.select([fd],[],[],0.2)
        if r:
            try: d=os.read(fd,65536)
            except OSError: return
            out.write(d)
            if b'\x1b[6n' in d: os.write(fd,b'\x1b[1;1R')
        if until and os.path.exists(until): return
drain(15)
if msg!='-':
    os.write(fd,msg.encode()); drain(1); os.write(fd,b'\r')
drain(60,done); drain(4)
os.system("ps -axo pid=,ppid=,args= | grep -E '__omp_worker|fm-omp' | grep -v grep | cut -c1-220 > %s.ps" % log)
try: os.killpg(pid,signal.SIGKILL)
except Exception: pass

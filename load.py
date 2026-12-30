"""Load test of a petstore executable: python load.py target/.../petstore.exe [requests per round]

Starts the program, warms it up and prints the median and the range of five rounds of requests over one connection,
for each of three endpoints. Port 8080 has to be free.
"""
import http.client
import os
import socket
import subprocess
import sys
import time

PATHS = ['/pet/1', '/pet/findByStatus?status=available', '/store/inventory']


def main():
    exe = os.path.abspath(sys.argv[1])
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 3000
    with socket.socket() as probe:
        if probe.connect_ex(('localhost', 8080)) == 0:
            sys.exit('port 8080 is in use')
    process = subprocess.Popen([exe], cwd=os.path.dirname(exe), stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL)
    try:
        connection = connect(process)

        def rate(path):
            start = time.perf_counter()
            for _ in range(count):
                connection.request('GET', path)
                response = connection.getresponse()
                response.read()
                if response.status != 200:
                    sys.exit('%s answered %d' % (path, response.status))
            return count / (time.perf_counter() - start)

        for path in PATHS:
            rate(path)
        for path in PATHS:
            rates = sorted(rate(path) for _ in range(5))
            print('%-40s median %.0f req/s (%.0f - %.0f)' % (path, rates[2], rates[0], rates[-1]))
    finally:
        process.kill()
        process.wait()


def connect(process):
    for _ in range(300):
        if process.poll() is not None:
            sys.exit('the program stopped with exit code %d' % process.returncode)
        try:
            connection = http.client.HTTPConnection('localhost', 8080, timeout=30)
            connection.request('GET', PATHS[0])
            connection.getresponse().read()
            return connection
        except OSError:
            time.sleep(0.2)
    sys.exit('the program does not answer on port 8080')


if __name__ == '__main__':
    main()

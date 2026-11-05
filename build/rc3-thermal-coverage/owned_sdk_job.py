"""Finite Windows JobObject for an explicitly pinned, newly created command.

No enumeration, PID reopen, name-based kill, breakaway or existing-process
assignment. The root is suspended until an exclusive kill-on-close job owns it.
Callers supply an independently reviewed exact command and immutable pins.
"""
import ctypes as C
from ctypes import wintypes as W
import hashlib
import json
import math
import msvcrt
import os
from pathlib import Path
import subprocess
import time

K = C.WinDLL('kernel32', use_last_error=True)
SIZE = C.c_size_t
ULONG64 = C.c_ulonglong
INVALID = C.c_void_p(-1).value

class SA(C.Structure):
    _fields_ = [('nLength', W.DWORD), ('lpSecurityDescriptor', W.LPVOID), ('bInheritHandle', W.BOOL)]

class STARTUP(C.Structure):
    _fields_ = [('cb', W.DWORD), ('lpReserved', W.LPWSTR), ('lpDesktop', W.LPWSTR), ('lpTitle', W.LPWSTR),
                ('dwX', W.DWORD), ('dwY', W.DWORD), ('dwXSize', W.DWORD), ('dwYSize', W.DWORD),
                ('dwXCountChars', W.DWORD), ('dwYCountChars', W.DWORD), ('dwFillAttribute', W.DWORD),
                ('dwFlags', W.DWORD), ('wShowWindow', W.WORD), ('cbReserved2', W.WORD),
                ('lpReserved2', C.POINTER(W.BYTE)), ('hStdInput', W.HANDLE),
                ('hStdOutput', W.HANDLE), ('hStdError', W.HANDLE)]

class STARTUPEX(C.Structure):
    _fields_ = [('StartupInfo', STARTUP), ('lpAttributeList', W.LPVOID)]

class PROCESS(C.Structure):
    _fields_ = [('hProcess', W.HANDLE), ('hThread', W.HANDLE), ('dwProcessId', W.DWORD), ('dwThreadId', W.DWORD)]

class BASICLIMIT(C.Structure):
    _fields_ = [('PerProcessUserTimeLimit', C.c_longlong), ('PerJobUserTimeLimit', C.c_longlong),
                ('LimitFlags', W.DWORD), ('MinimumWorkingSetSize', SIZE), ('MaximumWorkingSetSize', SIZE),
                ('ActiveProcessLimit', W.DWORD), ('Affinity', SIZE), ('PriorityClass', W.DWORD), ('SchedulingClass', W.DWORD)]

class IO(C.Structure):
    _fields_ = [(name, ULONG64) for name in ('ReadOperationCount', 'WriteOperationCount', 'OtherOperationCount',
                                          'ReadTransferCount', 'WriteTransferCount', 'OtherTransferCount')]

class EXTENDEDLIMIT(C.Structure):
    _fields_ = [('BasicLimitInformation', BASICLIMIT), ('IoInfo', IO), ('ProcessMemoryLimit', SIZE),
                ('JobMemoryLimit', SIZE), ('PeakProcessMemoryUsed', SIZE), ('PeakJobMemoryUsed', SIZE)]

class ACCOUNTING(C.Structure):
    _fields_ = [('TotalUserTime', C.c_longlong), ('TotalKernelTime', C.c_longlong),
                ('ThisPeriodTotalUserTime', C.c_longlong), ('ThisPeriodTotalKernelTime', C.c_longlong),
                ('TotalPageFaultCount', W.DWORD), ('TotalProcesses', W.DWORD),
                ('ActiveProcesses', W.DWORD), ('TotalTerminatedProcesses', W.DWORD)]

def signature(name, result, args):
    function = getattr(K, name)
    function.restype = result
    function.argtypes = args
    return function

create_job = signature('CreateJobObjectW', W.HANDLE, [W.LPVOID, W.LPCWSTR])
set_job = signature('SetInformationJobObject', W.BOOL, [W.HANDLE, C.c_int, W.LPVOID, W.DWORD])
query_job = signature('QueryInformationJobObject', W.BOOL, [W.HANDLE, C.c_int, W.LPVOID, W.DWORD, W.LPVOID])
assign_job = signature('AssignProcessToJobObject', W.BOOL, [W.HANDLE, W.HANDLE])
in_job = signature('IsProcessInJob', W.BOOL, [W.HANDLE, W.HANDLE, C.POINTER(W.BOOL)])
terminate_job = signature('TerminateJobObject', W.BOOL, [W.HANDLE, W.UINT])
terminate_suspended = signature('TerminateProcess', W.BOOL, [W.HANDLE, W.UINT])
resume = signature('ResumeThread', W.DWORD, [W.HANDLE])
wait = signature('WaitForSingleObject', W.DWORD, [W.HANDLE, W.DWORD])
exit_code = signature('GetExitCodeProcess', W.BOOL, [W.HANDLE, C.POINTER(W.DWORD)])
close = signature('CloseHandle', W.BOOL, [W.HANDLE])
create_file = signature('CreateFileW', W.HANDLE, [W.LPCWSTR, W.DWORD, W.DWORD, C.POINTER(SA), W.DWORD, W.DWORD, W.HANDLE])
initialize_attributes = signature('InitializeProcThreadAttributeList', W.BOOL, [W.LPVOID, W.DWORD, W.DWORD, C.POINTER(SIZE)])
update_attributes = signature('UpdateProcThreadAttribute', W.BOOL, [W.LPVOID, W.DWORD, SIZE, W.LPVOID, SIZE, W.LPVOID, W.LPVOID])
delete_attributes = signature('DeleteProcThreadAttributeList', None, [W.LPVOID])
create_process = signature('CreateProcessW', W.BOOL, [W.LPCWSTR, W.LPWSTR, W.LPVOID, W.LPVOID, W.BOOL,
                            W.DWORD, W.LPVOID, W.LPCWSTR, C.POINTER(STARTUPEX), C.POINTER(PROCESS)])

def checked(value, label):
    if not value:
        raise C.WinError(C.get_last_error(), label)
    return value

def active(job):
    info = ACCOUNTING()
    checked(query_job(job, 1, C.byref(info), C.sizeof(info), None), 'QueryInformationJobObject')
    return info.ActiveProcesses

def safe(path, absent=False):
    path = Path(path)
    if not path.is_absolute():
        raise RuntimeError('Absolute path required')
    for part in (path, *path.parents):
        try:
            status = part.lstat()
        except FileNotFoundError:
            continue
        if getattr(status, 'st_file_attributes', 0) & 0x400 or status.st_nlink != 1 and part.is_file():
            raise RuntimeError('Aliased job path: ' + str(part))
    if absent and path.exists():
        raise RuntimeError('Refuse overwrite: ' + str(path))
    return path

def run_owned(arguments, cwd, log_path, receipt_path, deadline_seconds, executable_sha256):
    """Return a receipt; nonzero/timeout/setup ambiguity is never success."""
    if not isinstance(arguments, list) or not arguments or any(not isinstance(v, str) or '\0' in v for v in arguments):
        raise ValueError('Exact nonempty string argument list required')
    if not isinstance(deadline_seconds, (int, float)) or not math.isfinite(deadline_seconds) or not 0.1 <= deadline_seconds <= 3600:
        raise ValueError('Finite deadline 0.1..3600seconds required')
    program, directory = safe(arguments[0]), safe(cwd)
    log_path, receipt_path = safe(log_path, absent=True), safe(receipt_path, absent=True)
    if not program.is_file() or not directory.is_dir() or len(executable_sha256) != 64:
        raise ValueError('Pinned existing executable/cwd required')
    receipt = {'schema': 1, 'state': 'pre_execution', 'arguments': arguments, 'cwd': str(directory),
               'deadline_seconds': deadline_seconds, 'root_created_suspended': False, 'assigned_before_resume': False,
               'kill_on_job_close': True, 'breakaway_enabled': False, 'inherited_handle_count': 2,
               'timed_out': False, 'exit_code': None, 'job_active_on_completion': None,
               'external_processes_opened_or_terminated': 0, 'automatic_retry': False}
    job = output = null = executable = None
    attributes = None
    process = PROCESS()
    resumed = assigned = False
    start = time.monotonic()
    with receipt_path.open('x', encoding='utf-8') as journal:
        def publish():
            journal.seek(0); json.dump(receipt, journal, indent=2); journal.write('\n'); journal.truncate(); journal.flush(); os.fsync(journal.fileno())
        try:
            # Deny executable replacement/write for the whole owned process lifetime.
            executable = create_file(str(program), 0x80000000, 1, None, 3, 0x80, None)
            if executable == INVALID:
                raise C.WinError(C.get_last_error(), 'Lock exact executable')
            fd = msvcrt.open_osfhandle(executable, os.O_RDONLY)
            executable = None
            with os.fdopen(fd, 'rb') as locked:
                actual = hashlib.file_digest(locked, 'sha256').hexdigest()
                if actual != executable_sha256:
                    raise RuntimeError('Executable hash drift before process creation')
                receipt['executable_sha256'] = actual
                job = checked(create_job(None, None), 'CreateJobObjectW')
                limit = EXTENDEDLIMIT(); limit.BasicLimitInformation.LimitFlags = 0x2000
                checked(set_job(job, 9, C.byref(limit), C.sizeof(limit)), 'Set kill-on-job-close')
                security = SA(C.sizeof(SA), None, True)
                output = create_file(str(log_path), 0x40000000, 1, C.byref(security), 1, 0x80, None)
                null = create_file('NUL', 0x80000000, 3, C.byref(security), 3, 0x80, None)
                if output == INVALID or null == INVALID:
                    raise C.WinError(C.get_last_error(), 'Create owned output/NUL handles')
                size = SIZE()
                initialize_attributes(None, 1, 0, C.byref(size))
                if not size.value:
                    raise C.WinError(C.get_last_error(), 'Attribute size')
                attribute_buffer = C.create_string_buffer(size.value)
                attributes = C.cast(attribute_buffer, W.LPVOID)
                checked(initialize_attributes(attributes, 1, 0, C.byref(size)), 'Initialize handle list')
                handles = (W.HANDLE * 2)(output, null)
                checked(update_attributes(attributes, 0, 0x20002, C.cast(handles, W.LPVOID), C.sizeof(handles), None, None), 'Limit inherited handles')
                startup = STARTUPEX(); startup.StartupInfo.cb = C.sizeof(startup)
                startup.StartupInfo.dwFlags = 0x100 | 1
                startup.StartupInfo.wShowWindow = 0
                startup.StartupInfo.hStdInput = null
                startup.StartupInfo.hStdOutput = startup.StartupInfo.hStdError = output
                startup.lpAttributeList = attributes
                command = C.create_unicode_buffer(subprocess.list2cmdline(arguments))
                checked(create_process(str(program), command, None, None, True, 0x08000000 | 4 | 0x80000,
                                       None, str(directory), C.byref(startup), C.byref(process)), 'Create suspended owned root')
                receipt['root_pid'] = process.dwProcessId
                receipt['root_created_suspended'] = True
                checked(assign_job(job, process.hProcess), 'Assign suspended root to exclusive job')
                assigned = True
                member = W.BOOL()
                checked(in_job(process.hProcess, job, C.byref(member)), 'Verify exact job membership')
                if not member.value:
                    raise RuntimeError('Suspended root not in owned job')
                receipt['assigned_before_resume'] = True
                receipt['state'] = 'owned_suspended_before_execution'; publish()
                if resume(process.hThread) == 0xffffffff:
                    raise C.WinError(C.get_last_error(), 'Resume owned root')
                resumed = True
                end = start + deadline_seconds
                while time.monotonic() < end:
                    remaining = max(1, min(250, int((end - time.monotonic()) * 1000)))
                    result = wait(process.hProcess, remaining)
                    if result == 0:
                        code = W.DWORD()
                        checked(exit_code(process.hProcess, C.byref(code)), 'Get owned root exit')
                        receipt['exit_code'] = code.value
                        if active(job) == 0:
                            break
                        time.sleep(min(0.025, max(0, end - time.monotonic())))
                    elif result != 258:
                        raise C.WinError(C.get_last_error(), 'Wait owned root')
                count = active(job)
                receipt['job_active_on_completion'] = count
                if count:
                    receipt['timed_out'] = True
                    checked(terminate_job(job, 1460), 'Terminate only owned job at deadline')
                    wait(process.hProcess, 5000)
                    receipt['state'] = 'deadline_failed_owned_job_terminated'
                elif receipt['exit_code'] == 0:
                    receipt['state'] = 'owned_job_completed'
                else:
                    receipt['state'] = 'owned_job_failed'
        except Exception as error:
            receipt['state'] = 'owned_job_setup_or_execution_failed'
            receipt['error'] = type(error).__name__ + ': ' + str(error)
            if process.hProcess and not resumed and not assigned:
                # Only the handle returned by our still-suspended CreateProcess.
                terminate_suspended(process.hProcess, 1450)
                wait(process.hProcess, 5000)
            raise
        finally:
            if job:
                close(job)  # Kills only our assigned job descendants, also on exception.
            if process.hThread:
                close(process.hThread)
            if process.hProcess:
                close(process.hProcess)
            if attributes:
                delete_attributes(attributes)
            for handle in (output, null, executable):
                if handle and handle != INVALID:
                    close(handle)
            receipt['elapsed_seconds'] = time.monotonic() - start
            publish()
    return receipt

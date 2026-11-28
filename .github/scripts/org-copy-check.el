;;; org-copy-check.el --- Compare the Org functions we advise with our copy  -*- lexical-binding: t -*-

;; Copyright (C) 2026 Andrea Alberti

;; SPDX-License-Identifier: GPL-3.0-or-later

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:
;;
;; `pretty-tables-for-org' advises Org's `org-table--shrink-columns',
;; `org-table-expand' and `org-indent-add-properties'.  The files in
;; `test/fixtures' hold a copy of them, and of
;; `org-indent-refresh-maybe', which calls `org-indent-add-properties'
;; after a change.  This script reads each definition from the source of
;; the Emacs that runs it and from the copy, drops their docstrings
;; (reading them drops comments and whitespace), and compares them.
;; When they differ, it prints a unified diff and exits with status 1;
;; when it cannot find a definition, with status 2.
;;
;;   emacs -Q -batch -l .github/scripts/org-copy-check.el
;;
;; CI runs it on Emacs 31.1 and snapshot, in a job that is allowed to
;; fail.

;;; Code:

(require 'find-func)
(require 'pp)
(require 'org-table)
(require 'org-indent)

(defconst org-copy-check-functions
  '((org-table--shrink-columns . "org-table-shrink.el")
    (org-table-expand . "org-table-shrink.el")
    (org-indent-add-properties . "org-indent.el")
    (org-indent-refresh-maybe . "org-indent.el"))
  "The Org functions compared with the copy, each with its file of copies.")

(defconst org-copy-check-directory
  (expand-file-name "../../test/fixtures/"
                    (file-name-directory (or load-file-name buffer-file-name)))
  "The directory of the files of copies.")

(defun org-copy-check--without-docstring (form)
  "Return the `defun' FORM without its docstring."
  (if (and (eq (car-safe form) 'defun) (stringp (nth 3 form)))
      (append (seq-take form 3) (nthcdr 4 form))
    form))

(defun org-copy-check--read-defun (function buffer)
  "Return the `defun' of FUNCTION read from BUFFER, or nil."
  (with-current-buffer buffer
    (save-excursion
      (goto-char (point-min))
      (when (re-search-forward
             (format "^(defun %s[ \n]" (regexp-quote (symbol-name function)))
             nil t)
        (goto-char (match-beginning 0))
        (read (current-buffer))))))

(defun org-copy-check--emacs-defun (function)
  "Return the `defun' of FUNCTION read from the source of this Emacs, or nil."
  (when-let* ((found (ignore-errors (find-function-noselect function t))))
    (with-current-buffer (car found)
      (save-excursion
        (goto-char (cdr found))
        (read (current-buffer))))))

(defun org-copy-check--diff (expected actual)
  "Return a unified diff of the forms EXPECTED and ACTUAL, as a string."
  (let ((old (make-temp-file "org-copy-" nil ".el" (pp-to-string expected)))
        (new (make-temp-file "org-emacs-" nil ".el" (pp-to-string actual))))
    (unwind-protect
        (with-temp-buffer
          (call-process "diff" nil t nil "-u"
                        "--label" "copy (test/fixtures)" "--label"
                        (format "Emacs %s, Org %s" emacs-version (org-version))
                        old new)
          (buffer-string))
      (delete-file old)
      (delete-file new))))

(defun org-copy-check ()
  "Compare `org-copy-check-functions' with the copy; exit with a status."
  (let ((status 0))
    (pcase-dolist (`(,function . ,file) org-copy-check-functions)
      (let* ((file (expand-file-name file org-copy-check-directory))
             (expected (org-copy-check--read-defun
                        function (find-file-noselect file)))
            (actual (org-copy-check--emacs-defun function)))
        (cond
         ((null expected)
          (message "%s: not in %s" function file)
          (setq status 2))
         ((null actual)
          (message "%s: not defined, or no source found, in Emacs %s, Org %s"
                   function emacs-version (org-version))
          (setq status 2))
         ((equal (org-copy-check--without-docstring expected)
                 (org-copy-check--without-docstring actual))
          (message "%s: same as the copy in Emacs %s, Org %s"
                   function emacs-version (org-version)))
         (t
          (message "%s: differs from the copy in Emacs %s, Org %s:\n%s"
                   function emacs-version (org-version)
                   (org-copy-check--diff
                    (org-copy-check--without-docstring expected)
                    (org-copy-check--without-docstring actual)))
          (setq status (if (= status 2) 2 1))))))
    (kill-emacs status)))

(org-copy-check)

;;; org-copy-check.el ends here

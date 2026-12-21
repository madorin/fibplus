{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{  English error messages.                                      }
{                                                               }
{    FIBPlus is based in part on the product                    }
{    Free IB Components, written by Gregory H. Deatz for        }
{    Hoagland, Longo, Moran, Dunst & Doukas Company.            }
{    mailto:gdeatz@hlmdd.com                                    }
{                                                               }
{    Copyright (c) 1998-2007 Devrace Ltd.                       }
{    Written by Serge Buzadzhy                                  }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

  FIBErrorMessages: array[TFIBClientError] of string = (
    'Unknown error.',
    'Unsupported feature.',
    'Not permitted.',
    'Temporary file access error.',
    'Database connection timed out.',
    'Cannot set database.',
    'Cannot set transaction.',
    'Operation cancelled at user''s request.',
    'DPB Constant (isc_dpb_%s) is unsupported.',
    'DPB Constant (%s) is unknown.',
    'TPB Constant (isc_tpb_%s) is unsupported.',
    'TPB Constant (%s) is unknown.',
    '%s: Cannot perform operation -- DB is not open.',
    'Cannot perform operation -- DB is currently open.',
    'Database name is missing.',
    '%s: Transaction is not active.',
    '%s: Transaction is active.',
    'Timeout values cannot be negative.',
    '%s: No databases are listed in transaction component.',
    '%s: Updating wrong database.',
    '%s: Updating wrong transaction.',
    'Database not assigned for %s.',
    'Transaction not assigned for %s.',
    'XSQLDA index out of range.',
    'XSQLDA name does not exist (%s).',
    'End of file.',
    'Beginning of file.',
    '%s: Invalid statement handle.',
    'Can''t %s because %s dataset open.',
    'Can''t %s because %s dataset closed.',
    'Unknown SQL Data type (%d).',
    'Invalid column index (index exceeds permitted range).',
    'Invalid parameter index (index exceeds permitted range).',
    'Invalid data conversion.',
    'Column cannot be set to null (%s)',
    'Blob stream cannot be read.',
    'Blob stream cannot be written.',
    'Can''t %s, because query is empty.',
    'Can''t "open" a non-select statement. Use ExecQuery.',
    'No access to field "%s".',
    'Field "%s" is read-only.',
    'Field "%s" not found.',
    'DataSet not in Edit or Insert mode. (%s)',
    'Not editing.',
    'Can''t insert into dataset. (%s)',
    'Can''t post. (%s)',
    'Can''t update. (%s)',
    'Can''t delete from dataset. (%s)',
    'Can''t refresh row. (%s)',
    'Buffer not set.',
    'Circular references not permitted. (%s)',
    'SQL Parse Error in '+':%s ' + CRLF + CRLF + '%s',
    'User abort.',
    'Data set is uni-directional.',
    'Cannot create shared resource. (Windows error %d)',
    'Windows API error. (Windows error %d [$%.8x])',
    'Column lists do not match.',
    'Column types don''t match. (From index: %d, To index: %d)',
    'Can''t end a shared transaction unless it is forced and equal to the transaction''s TimeoutAction.',
    'Column "%s" is not an array field', // feNotIsArrayField
    'Dimension %d doesn''t exist in "%s"', // feWrongDimension
    'SQL Dialect invalid', // feSQLDialectInvalid
    'Firebird client library not found. Install the Firebird client to use this functionality', // feIBMissing
    '%s is an InterBase 6 function. Please upgrade to InterBase 6 to use this functionality',
    'Cannot perform operation -- service is not attached',
    'Cannot perform operation -- service is attached',
    'Server Name Missing',
    'Query Parameters missing or incorrect',
    'Start Parameters missing or incorrect',
    'Unexpected Output buffer value',
    'Generic ServiceStart not applicable: Use Specific Procedures to set configuration params',
    'SPB Constant Not supported',
    'SPB Constant Unknown',
    'Field Size too small. Field %s.%s',
    '%s. Can''t use limited cache. '#13#10 +
      'CachedUpdates must be False,'#13#10 +
      'Select must have "Order by" clause,'#13#10 +
      'All order fields must exist in fields section'#13#10 +
      'Select can''t use params with prefix "NEW_"'#13#10 +
      'UpdateTransaction must be equal to Transaction or AutoCommit=True',
    'Error in %s. FieldList is empty.',
    '%s can''t use field "%s"',
    '%s is a Firebird 2 function. Please upgrade to Firebird 2 to use this functionality',
    '%s is not supported by %s',
    '%s is not supported by the client library %s',
    'Array column %s.%s not found',
    'Array %s.%s: the name %s is too long',
    'Array %s.%s has %d dimension(s), %d index(es) given',
    'Array %s.%s: can''t convert "%s" to the element type',
    'Array %s.%s: element type %d is not supported',
    'Array %s.%s: the string "%s" is longer than %d bytes',
    'Array %s.%s: the value is not an array',
    'Array %s.%s has %d dimension(s), the value has %d',
    'Array %s.%s: the value has %d bytes instead of %d',
    'Array %s.%s: index %d is out of the bounds %d:%d of dimension %d',
    'Array %s.%s: the bounds %d:%d of dimension %d don''t fit TISC_ARRAY_BOUND',
    'Array %s.%s: dimension %d has %d element(s), the value has %d',
    'Parameter %s is not an array',
    'Code page %d is not available on this system',
    'Cannot transliterate the character "%s" (U+%s) at position %d of %s to code page %d',
    '%s: Can''t find or parse ORDER BY statement.',
    '%s.' + CRLF + 'Field %s is used in the order, but is not in the fields of SelectSQL',
    '%s: Can''t load metadata.',
    'The value of %s has %d bytes, the maximum is %d',
    'Invalid value "%s" in %s',
    'Blob file %s, parameter %s: %s',
    '%s: the batch data has charset %s, the connection has charset %s',
    'The value of %s has a character that code page %d doesn''t have',
    '%s: format version %d is not supported, the maximum is %d',
    'Array %s.%s: the string "%s" is longer than %d characters',
    '%s: OnUpdateRecord left UpdateAction as uaFail, the row was not applied'
  );

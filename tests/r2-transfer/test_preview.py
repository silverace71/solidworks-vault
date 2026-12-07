import hashlib
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import MagicMock
from botocore.exceptions import ClientError

spec = importlib.util.spec_from_file_location('preview_service', Path(__file__).resolve().parents[2] / 'server/linux/r2-transfer/service.py')
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)

class PreviewTests(unittest.TestCase):
    def setUp(self):
        m.R2_BUCKET='private-bucket'; m.R2_ACCOUNT_ID='a'*32
        self.data=b'\xff\xd8preview\xff\xd9'
        self.digest=hashlib.sha256(self.data).hexdigest()
        self.key='previews/v1/'+self.digest+'.jpg'
        self.s3=MagicMock()
        self.s3.generate_presigned_url.return_value=f'https://{m.R2_ACCOUNT_ID}.r2.cloudflarestorage.com/{m.R2_BUCKET}/{self.key}?X-Amz-Signature=example'
    def test_new_preview_is_private_and_deduplicated(self):
        self.s3.head_object.side_effect=ClientError({'Error':{'Code':'404'}},'HeadObject')
        self.assertIn(self.key,m.store_browser_preview(self.s3,self.data)['url'])
        self.s3.put_object.assert_called_once_with(Bucket=m.R2_BUCKET,Key=self.key,Body=self.data,ContentType='image/jpeg',CacheControl='private, max-age=900',Metadata={'sha256':self.digest})
        self.s3.head_object.side_effect=None
        self.s3.head_object.return_value={'ContentLength':len(self.data),'Metadata':{'sha256':self.digest}}
        m.store_browser_preview(self.s3,self.data)
        self.assertEqual(1,self.s3.put_object.call_count)
    def test_bad_preview_rejected(self):
        with self.assertRaises(m.ClientError): m.store_browser_preview(self.s3,b'<html>no</html>')
        self.s3.head_object.assert_not_called()
    def test_wrong_content_metadata_rejected(self):
        self.s3.head_object.return_value={'ContentLength':1,'Metadata':{}}
        with self.assertRaises(m.ClientError): m.store_browser_preview(self.s3,self.data)
        self.s3.generate_presigned_url.assert_not_called()

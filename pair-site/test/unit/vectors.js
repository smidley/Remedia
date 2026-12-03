// The lock's two test vectors: the bytes any implementation of it must give. Web APIs only: a
// browser loads this file too.
const json = '{"v":1,"jellyfin":{"address":"jellyfin.example.com","username":"Pat","password":"correct horse battery"}}';

// A package with every field, as the page makes it from what is typed. The lock is the same for any
// package: this pins the fields, which the Apple TV's side has to read from the same text.
export const FULL = '{"v":1,"jellyfin":{"address":"jellyfin.example.com","username":"Pat","password":"correct horse battery"},'
  + '"seerr":{"address":"requests.example.com"},'
  + '"liveTV":{"address":"http://tv.example.com:9191","username":"pat","password":"xc pass"}}';

// Addresses the two sides have to read alike. What the page sends, the Apple TV reads; what the
// Apple TV could not read, the page says on the phone. The Apple TV's tests hold the same two lists.
export const ADDRESSES = {
  sent: ['jellyfin.example.com', 'jellyfin.example.com:8920', 'https://jellyfin.example.com/', 'http://192.168.1.100:8096',
    '192.168.1.100:8096', 'nas:5055', 'nas.local', 'HTTPS://Jellyfin.Example.com', 'jellyfin.example.com/jellyfin',
    '[fd00::1]:8096', 'bücher.example', 'http:\\\\nas:5055', 'tv.example.com/output/m3u/Kids', 'requests.example.com/seerr?next=1#top',
    '[192.168.1.100]:8096'],
  refused: ['requests.example.com:5O55', 'http://', 'https://', 'host:80:90', 'fd00::1', '%72equests.example.com',
    'requests.example.com%2Fevil.example', 'nas|box:8096', 'jellyfin.example.com`'],
  // this machine or its local link: what the Apple TV must not be aimed at
  local: ['127.0.0.1:8096', 'http://127.1', 'localhost:8096', 'media.localhost', '0x7f000001', '0.0.0.0:8096',
    '[::1]:8096', '[::]', '[::ffff:127.0.0.1]', '169.254.10.20', '[fe80::1]:8096', '[FEBF::1]'],
};

export const A = {
  tvPrivate: '739faebe874b524606c5164f4f04606c196d28c3136d4726b1a4d0aafa7cffa3',
  tvPublic: [
    '04a28b3d85c945ce043796987106f786a4347fa4b17fa5cd904d3da2d25bc29a',
    '643497ff367fa3bfdc38b801da246ee2e4818e6039fb834d26d93321c395ba1a',
    '8d'].join(''),
  link: 'https://pair.remediatv.com/#1.BKKLPYXJRc4EN5aYcQb3hqQ0f6Sxf6XNkE09otJbwppkNJf_Nn-jv9w4uAHaJG7i5IGOYDn7g00m2TMhw5W6Go0',
  id: '60167df90017dfaecaf3eb8318884b64',
  number: '8467\u00a00715',
  senderPrivate: '808f59d3bb4aa0aae83b8ee7c609922033eaf08a90582c9bceefdbc07569bb45',
  senderPublic: [
    '043ca65000fc226d6e2182251151f564f47bbb49d0e7f176021b165b9bd12275',
    'dd51bf1956814ef81e0081615e2224d6cd4640e86f70757a496c81572fd50335',
    'c7'].join(''),
  nonce: '000000000000000000000001',
  package: json,
  sha256: 'afb37a4b73545d757035bba28320d06a6f75f94a596d93e4623ed38ad4ea65b2',
};

export const B = {
  tvPrivate: '64bd62c1db4c52b72a01d038fe8227d4a234c35873fa6df7c67316197e884ba1',
  tvPublic: [
    '04b4b78bacdfe2743e58c552eec94a9ea73ef27abb3d75efee1aa8959f765c2b',
    '1f0bf2486af1a038fa8fa05922d17c1b36eea5d19264de5a4fbb7249acb2e927',
    'b6'].join(''),
  link: 'https://pair.remediatv.com/#1.BLS3i6zf4nQ-WMVS7slKnqc-8nq7PXXv7hqolZ92XCsfC_JIavGgOPqPoFki0XwbNu6l0ZJk3lpPu3JJrLLpJ7Y',
  id: '2595bd06c0754c5e9058ad724a5f6010',
  number: '6362\u00a01825',
  senderPrivate: '5db62d3dcd062c71663875ef3d14a4139d5bacf29fe9646d1b6c7468c9c9c217',
  senderPublic: [
    '046d8ee54eb601c7bbe76d839173ebf2f28495f6f8bb7e762de1de3eceaf4eb6',
    '4c8c7694c2af4f8918a3fdc1b16ac9d5087fbb7c74a1583a469ddd0bd5546fbe',
    'dc'].join(''),
  nonce: '0102030405060708090a0b0c',
  package: json,
  sha256: '79f9dded627b307f330adbcee17620e6c22c4c80a8ab7cbe56f595aa7bb494eb',
};

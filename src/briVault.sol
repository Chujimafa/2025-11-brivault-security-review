// SPDX-License-Identifier: MIT

pragma solidity ^0.8.24;

import {ERC4626} from "@openzeppelin/contracts/token/ERC20/extensions/ERC4626.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "../lib/openzeppelin-contracts/contracts/access/Ownable.sol";
// @audit -high should use safeMath instead Math 
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";



contract BriVault is ERC4626, Ownable {

    using SafeERC20 for IERC20;
    
    uint256 public participationFeeBsp;
    // q public private? 
    uint256 constant BASE = 10000;
    uint256 constant PARTICIPATIONFEEBSPMAX = 300; 
    /**
    @dev participationFee address
     */
    // @follow-up private is not safe? should everybody know it?
    address private participationFeeAddress;
    // @audit-info immutable
    uint256 public eventStartDate;
    
    uint256 public eventEndDate;

    uint256 public  stakedAmount;

    uint256 public totalAssetsShares;

    string public winner;

    uint256 public finalizedVaultAsset;

    uint256 public totalWinnerShares;

    uint256 public totalParticipantShares;

    bool public _setWinner;

    uint256 public winnerCountryId;


    // minimum amount to join in.
    uint256 public  minimumAmount; 

    // number of participants 
    uint256 public numberOfParticipants;

    // Array of teams 
    string[48] public teams;
    address[] public usersAddress;

    // Error Logs
    error eventStarted();
    error lowFeeAndAmount();
    error invalidCountry();
    error eventNotEnded();
    error didNotWin();
    error notRegistered();
    error winnerNotSet();
    error noDeposit();
    error eventNotStarted();
    error WinnerAlreadySet();
    error limiteExceede();

    event deposited (address indexed _depositor, uint256 _value);
    // @follow-up
    event CountriesSet(string[48] country);
    event WinnerSet (string winnerSet);
    event joinedEvent (address user, uint256 _countryId);
    event Withdraw (address user, uint256 _amount);  

    mapping (address => uint256) public stakedAsset;
    mapping (address => string) public userToCountry;
    //q what is this mapping 
    //e maybe user->countryId->shares
    mapping(address => mapping(uint256 => uint256)) public userSharesToCountry;
    
    // e asset is the underlying token for the vault
    constructor (IERC20 _asset, uint256 _participationFeeBsp, uint256 _eventStartDate, address _participationFeeAddress, uint256 _minimumAmount, uint256 _eventEndDate) ERC4626 (_asset) ERC20("BriTechLabs", "BTT") Ownable(msg.sender) {
         if (_participationFeeBsp > PARTICIPATIONFEEBSPMAX){
            revert limiteExceede();
         }
         // @audit-info should change to immutable         
         participationFeeBsp = _participationFeeBsp;
         eventStartDate = _eventStartDate;
         eventEndDate = _eventEndDate;
         participationFeeAddress = _participationFeeAddress;
         minimumAmount = _minimumAmount;
         _setWinner = false;
    }

    modifier winnerSet () {
        if (_setWinner != true) {
          revert winnerNotSet();
        }
        _;
    }

    /**----------------------------- Admin Functions ----------------------------------- */

    /**
        @notice sets the countries for the tournament
     */
    // @audit -m protential dos
 function setCountry(string[48] memory countries) public onlyOwner {
    for (uint256 i = 0; i < countries.length; ++i) {
        teams[i] = countries[i];
    }
    emit CountriesSet(countries);
}

    /**
        @notice sets the winner at the end of the tournament 
     */
    function setWinner(uint256 countryIndex) public onlyOwner returns (string memory) {
        // @audit  Miners can manipulate block.timestamp by several seconds, potentially affecting time-dependent contract logic.
        if (block.timestamp <= eventEndDate) {
            revert eventNotEnded();
        }

        require(countryIndex < teams.length, "Invalid country index");

        if (_setWinner) {
            revert WinnerAlreadySet();
        }

        winnerCountryId = countryIndex;
        winner = teams[countryIndex];

        _setWinner = true;

        // e get each user of the share of winnercountry
        _getWinnerShares();
        // e get the balance of vault, check how much money it is 
        _setFinallizedVaultBalance();

        emit WinnerSet (winner);
        
        return winner;

    }

    /**
     * @notice sets the finalized vault balance
     */
    function _setFinallizedVaultBalance () internal returns (uint256) {
    // @audit  Miners can manipulate block.timestamp by several seconds, potentially affecting time-dependent contract logic.
        if (block.timestamp <= eventStartDate) {
            revert eventNotStarted();
        }
        // q where the user depoiste? here or the other address?where the money from 
        
        return finalizedVaultAsset = IERC20(asset()).balanceOf(address(this));
    }

    /**
        @notice calculates the shares
     */
    // @audit-info what is assets
    // 
    function _convertToShares(uint256 assets) internal view returns (uint256 shares) {
        // e balance of vault,asset() is the address of _assert, which isUnderlying token
        uint256 balanceOfVault = IERC20(asset()).balanceOf(address(this));
        // e totalsupply is the total amount of BTT minted
        uint256 totalShares = totalSupply(); // total minted BTT shares so far
        // q ?
        if (totalShares == 0 || balanceOfVault == 0) {
            // First depositor: 1:1 ratio
            return assets;
        }
        shares = Math.mulDiv(assets, totalShares, balanceOfVault);
    }


    /**
    @notice get the winner
     */
    function getWinner () public view returns (string memory) {
        return winner;
    }


    /**
        @notice get country 
     */
    function getCountry(uint256 countryId) external view returns (string memory) {

         if (bytes(teams[countryId]).length == 0) {
            revert invalidCountry();
        }

        return teams[countryId];
    }

    /**
        @notice get winnerShares
     */
    function _getWinnerShares () internal returns (uint256) {
        // @audit dos
        // e get each user in the winner country's shares
        for (uint256 i = 0; i < usersAddress.length; ++i){
            address user = usersAddress[i]; 
           totalWinnerShares += userSharesToCountry[user][winnerCountryId];
        }
        return totalWinnerShares;
    }

// q assets? what is assets
    function _getParticipationFee(uint256 assets) internal view returns (uint256) {
        return (assets * participationFeeBsp) / BASE;
    }

    /** 
        @dev allows users to deposit for the event.
     */
    // @audit -H should override _deposit not deposit
    // mint function will not work, and not check can deposit max the receiver has 
    function deposit(uint256 assets, address receiver) public override returns (uint256) {
        require(receiver != address(0));

        if (block.timestamp >= eventStartDate) {
            revert eventStarted();
        }

        uint256 fee = _getParticipationFee(assets);
        // charge on a percentage basis points
        if (minimumAmount + fee > assets) {
            revert lowFeeAndAmount();
        }

        uint256 stakeAsset = assets - fee;

        stakedAsset[receiver] = stakeAsset;


        uint256 participantShares = _convertToShares(stakeAsset);
        // @audit -high reentracy

        IERC20(asset()).safeTransferFrom(msg.sender, participationFeeAddress, fee);

        IERC20(asset()).safeTransferFrom(msg.sender, address(this), stakeAsset);
        // @audit -high mint receiver not msg.sender ?

        _mint(msg.sender, participantShares);


        emit deposited (receiver, stakeAsset);

        return participantShares;
    }

    /**
        @dev allows users to join the event 
    */
   // q can user join 2 or 3 times in one play?
   // @audit -M chould join 2 times and cannot withdraw
    function joinEvent(uint256 countryId) public {
        if (stakedAsset[msg.sender] == 0) {
            revert noDeposit();
        }

        // Ensure countryId is a valid index in the `teams` array
        if (countryId >= teams.length) {
            revert invalidCountry();
        }

        if (block.timestamp > eventStartDate) {
            revert eventStarted();
        }

        
        userToCountry[msg.sender] = teams[countryId];

        
        uint256 participantShares = balanceOf(msg.sender);
        userSharesToCountry[msg.sender][countryId] = participantShares;

        usersAddress.push(msg.sender);

        numberOfParticipants++;
        totalParticipantShares += participantShares;

        emit joinedEvent(msg.sender, countryId);
    }


    /**
        @dev cancel participation
     */
    function cancelParticipation () public  {
        if (block.timestamp >= eventStartDate){
           revert eventStarted();
        }

        uint256 refundAmount = stakedAsset[msg.sender];

        stakedAsset[msg.sender] = 0;

        uint256 shares = balanceOf(msg.sender);
        
        _burn(msg.sender, shares);

        IERC20(asset()).safeTransfer(msg.sender, refundAmount);


    }

        /**
            @dev allows users to withdraw. 
        */
// @audit -M if join 2 times , the 1st money cannot take out
    function withdraw() external winnerSet {
        if (block.timestamp < eventEndDate) {
            revert eventNotEnded();
        }
        //q can only join one time,if join 2 time , the money will be fronzen
        if (
            keccak256(abi.encodePacked(userToCountry[msg.sender])) !=
            keccak256(abi.encodePacked(winner))
        ) {
            revert didNotWin();
        }
        uint256 shares = balanceOf(msg.sender);

        uint256 vaultAsset = finalizedVaultAsset;
        uint256 assetToWithdraw = Math.mulDiv(shares, vaultAsset, totalWinnerShares);
        
        _burn(msg.sender, shares);

        IERC20(asset()).safeTransfer(msg.sender, assetToWithdraw);

        emit Withdraw(msg.sender, assetToWithdraw);
    }


}
